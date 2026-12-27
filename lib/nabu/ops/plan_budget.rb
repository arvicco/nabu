# frozen_string_literal: true

require "yaml"
require_relative "../errors"
require_relative "../reader_commands"
require_relative "plan_census"

module Nabu
  module Ops
    # The declared budgets of the plan census (config/plan_budgets.yml):
    # which tables count as large, every reader surface with the probes
    # that exercise it, and the short list of exceptions each surface is
    # allowed — a full scan of a named table, a statement that may repeat
    # per row, a plan that may change with the data — each with its
    # reason, and `mend: true` on the ones that are faults waiting for a
    # fix rather than the nature of the command.
    #
    # Every reader command (Nabu::ReaderCommands::NAMES) has an entry, or
    # the check fails: a new surface cannot slip past it. A command that
    # reads nothing is declared `reads: nothing` with its reason.
    class PlanBudget
      DEFAULT_PATH = File.expand_path("../../../config/plan_budgets.yml", __dir__)
      # Surfaces that are not in the reader-command list but are probed
      # all the same: the passage sample export and the status table answer
      # readers' tasks in the scenario set.
      EXTRA_SURFACES = %w[export status].freeze

      Probe = Data.define(:surface, :argv) do
        def label = argv.join(" ")
      end

      # One finding: the probe, the rule broken, and a one-line detail.
      Finding = Data.define(:probe, :rule, :detail) do
        def to_s = "#{probe.label}: #{rule} — #{detail}"
      end

      attr_reader :large_tables, :surfaces

      def self.load(path = DEFAULT_PATH)
        new(YAML.safe_load_file(path))
      end

      def initialize(data)
        @large_tables = Array(data.fetch("large_tables")).to_set
        @surfaces = data.fetch("surfaces")
      end

      # The reader surfaces with no entry, and the entries naming no
      # surface: both must be empty.
      def missing_surfaces = (ReaderCommands::NAMES + EXTRA_SURFACES) - surfaces.keys
      def unknown_surfaces = surfaces.keys - ReaderCommands::NAMES - EXTRA_SURFACES

      def probes
        surfaces.flat_map do |name, entry|
          Array(entry["probes"]).map { |argv| Probe.new(surface: name, argv: argv.map(&:to_s)) }
        end
      end

      # The findings of one probe run on the small library and on the
      # library enlarged (Census Runs). +large+ may be nil (the live
      # reading has one library only); +large_tables+ defaults to the
      # declared list.
      def check(probe, small, large = nil, large_tables: @large_tables)
        entry = surfaces.fetch(probe.surface)
        findings = []
        findings.concat(run_findings(probe, small))
        findings.concat(scan_findings(probe, entry, small, large_tables))
        return findings unless large

        findings.concat(run_findings(probe, large))
        findings.concat(scan_findings(probe, entry, large, large_tables))
        findings.concat(growth_findings(probe, entry, small, large))
        findings.concat(flip_findings(probe, entry, small, large))
        findings.uniq
      end

      private

      def run_findings(probe, run)
        findings = []
        findings << Finding.new(probe: probe, rule: "error", detail: run.error.message) if run.error
        run.refused.each { |line| findings << Finding.new(probe: probe, rule: "refused write", detail: line) }
        findings
      end

      def scan_findings(probe, entry, run, large_tables)
        declared = Array(entry["scans"]).map { |row| row.fetch("table") }
        run.statements.flat_map do |statement|
          (PlanCensus.full_scans(statement).uniq & large_tables.to_a).reject { |table| declared.include?(table) }
                                                                     .map do |table|
            Finding.new(probe: probe, rule: "full scan of #{table}",
                        detail: "#{statement.database}: #{one_line(statement.sql)}")
          end
        end
      end

      def growth_findings(probe, entry, small, large)
        allowed = Array(entry["per_row"]).map { |row| row.fetch("match") }
        PlanCensus.growth(small.statements, large.statements).filter_map do |(database, sql), before, after|
          next if allowed.any? { |fragment| sql.include?(fragment) }

          Finding.new(probe: probe, rule: "a statement per row (#{before} → #{after} on the library ×4)",
                      detail: "#{database}: #{one_line(sql)}")
        end
      end

      def flip_findings(probe, entry, small, large)
        allowed = Array(entry["plan_flips"]).map { |row| row.fetch("match") }
        PlanCensus.plan_flips(small.statements, large.statements).filter_map do |(database, sql), before, after|
          next if allowed.any? { |fragment| sql.include?(fragment) }

          Finding.new(probe: probe, rule: "the plan changes on the library ×4",
                      detail: "#{database}: #{one_line(sql)} — #{before.to_a.inspect} → #{after.to_a.inspect}")
        end
      end

      def one_line(sql) = sql.gsub(/\s+/, " ").strip[0, 240]
    end
  end
end
