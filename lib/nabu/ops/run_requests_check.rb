# frozen_string_literal: true

require "date"

require_relative "run_approvals"
require_relative "run_request_migration"
require_relative "run_requests"

module Nabu
  module Ops
    # The run-requests probe of `rake boards:check` (architecture §20).
    # Three findings, each a FAILURE line:
    #
    #   register stale or hand-edited   the register file the settings
    #                                   overlay names differs from a fresh
    #                                   render (the "Rendered" date line
    #                                   ignored) AND the check could not
    #                                   re-render it — a re-render it
    #                                   could make is made here (the
    #                                   register is the cards' render, so
    #                                   nothing is lost) and said in a
    #                                   NOTE, never a failure
    #   asked past its gate             an asked card filed before the gate
    #                                   mark: the loop forgot `requests gate`
    #   old-shape record                local/config/run_approvals/ still
    #                                   exists, or a card is not format 3 —
    #                                   the no-leftovers guard, for good
    #
    # With no register path in the settings overlay (a public clone has no
    # overlay) the register finding is skipped, said in one note. Read
    # through the gateway (RunApprovals#all) and the renderer; the one
    # write is the register's re-render, through RunApprovals#render!.
    class RunRequestsCheck
      Report = Data.define(:findings, :notes) do
        def clean? = findings.empty?
      end

      RENDERED = /^Rendered by .* Rendered \d{4}-\d{2}-\d{2}\.$/

      # +register+: the register path, or :settings (the overlay's key).
      def initialize(local_dir:, register: :settings, today: -> { Time.now.utc.to_date })
        @local_dir = local_dir
        @register = register == :settings ? RunApprovals.register_path(local_dir) : register
        @gateway = RunApprovals.new(dir: RunApprovals.dir(local_dir), register: nil)
        @today = today
      end

      def run
        findings = []
        notes = []
        old = RunRequestMigration.old_dir(@local_dir)
        findings << "old-shape record: #{old} still exists — bin/nabu requests migrate" if Dir.exist?(old)
        cards = read(findings)
        return Report.new(findings: findings, notes: notes) if cards.nil?

        gate = @gateway.gate_mark
        late = gate ? cards.select { |card| card.asked? && card.asked.at < gate["at"] } : []
        late.each do |card|
          findings << "asked past its gate: #{card.name} (asked #{card.asked.day}) — bin/nabu requests gate"
        end
        register_finding(cards, gate, findings, notes)
        Report.new(findings: findings, notes: notes)
      end

      private

      def read(findings)
        return [] unless Dir.exist?(@gateway.dir)

        @gateway.all
      rescue RunApprovals::Error => e
        findings << "old-shape record or unreadable card: #{e.message}"
        nil
      end

      def register_finding(cards, gate, findings, notes)
        if @register.nil?
          notes << "run requests register: skipped: no register path set"
          return
        end

        return if fresh?(cards, gate)

        line = rerender
        if fresh?(cards, gate)
          notes << "run requests register: stale or hand-edited — re-rendered by the check " \
                   "(bin/nabu requests render): #{line}"
          return
        end

        findings << "register stale or hand-edited: #{@register} — bin/nabu requests render " \
                    "(the check could not re-render it: #{line})"
      end

      def fresh?(cards, gate)
        fresh = @gateway.register_text(cards, gate, today: @today.call)
        written = File.file?(@register) ? File.read(@register, encoding: Encoding::UTF_8) : nil
        !written.nil? && undated(written) == undated(fresh)
      end

      # The re-render `bin/nabu requests render` makes, through the one
      # writer (RunApprovals#render!, under its lock): the register holds
      # nothing the cards do not, so nothing is lost. Its one line.
      def rerender
        RunApprovals.new(dir: @gateway.dir, register: @register).render!
      rescue RunApprovals::Error => e
        e.message
      end

      def undated(text) = text.gsub(RENDERED, "")
    end
  end
end
