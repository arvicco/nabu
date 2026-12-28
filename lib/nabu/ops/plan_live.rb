# frozen_string_literal: true

require "sqlite3"
require_relative "plan_budget"
require_relative "plan_census"

module Nabu
  module Ops
    # The plan census on the live library (`rake plans:live`), for the
    # gate's tooling review: every probe of config/plan_budgets.yml run
    # once, READ-ONLY (PlanCensus refuses any write before SQLite sees
    # it), each statement's plan read on the live connection, and every
    # full scan of a table the live library's own statistics call large
    # reported — undeclared ones FLAGGED with the table's size, declared
    # ones listed with their reason. One library only, so the per-row
    # and plan-flip rules stay with the suite's four-fold comparison.
    # Nothing is timed.
    class PlanLive
      # const: the size at which a table counts as large (rows), a judgement, not a census
      THRESHOLD = 100_000
      SHADOW = /_(?:docsize|content|data|idx|config)\z/

      Report = Data.define(:lines, :flagged) do
        def clean? = flagged.zero?
      end

      # +around+: a callable taking a block, wrapped round each probe run
      # (the tests point Config.load at a fixture library through it).
      def initialize(config:, budget:, cli:, threshold: THRESHOLD, progress: nil, around: nil)
        @config = config
        @budget = budget
        @cli = cli
        @threshold = threshold
        @progress = progress
        @around = around || ->(&block) { block.call }
        @counted = Set.new
      end

      # table => rows, for every table of every database in the library's
      # db folder that reaches the threshold (see table_sizes; a full-text
      # index is sized by its per-document shadow table).
      def large_tables
        @large_tables ||= Dir[File.join(@config.db_dir, "*.sqlite3")].each_with_object({}) do |path, sizes|
          table_sizes(path).each { |table, rows| sizes[table] = [sizes[table].to_i, rows].max if rows >= @threshold }
        end
      end

      def run
        lines = []
        flagged = 0
        say = lambda do |line|
          lines << line
          @progress&.call(line)
        end
        say.call("plans:live — #{large_tables.size} large tables (#{@threshold} rows or more) in #{@config.db_dir}")
        @budget.probes.each do |probe|
          run = @around.call { PlanCensus.run(probe.argv, cli: @cli, read_only: true) }
          findings = @budget.check(probe, run, large_tables: large_tables.keys.to_set)
          flagged += findings.size
          say.call("#{findings.empty? ? 'ok  ' : 'FLAG'} nabu #{probe.label} · #{run.statements.size} statements")
          findings.each { |finding| say.call("     FLAG #{sized(finding)}") }
          declared(probe, run).each { |line| say.call("     declared: #{line}") }
        end
        say.call(flagged.zero? ? "plans:live — clean" : "plans:live — #{flagged} finding(s) flagged")
        Report.new(lines: lines, flagged: flagged)
      end

      private

      # table => rows for one database file: the statistics table's row
      # count where the file has one for the table, else a count bounded
      # at the threshold (never a table's largest key: a small table keyed
      # by passage id is small); a virtual table by its per-document
      # shadow table.
      def table_sizes(path)
        db = SQLite3::Database.new(path, readonly: true)
        names = db.execute("SELECT name, sql FROM sqlite_master WHERE type = 'table'")
        virtual = names.filter_map { |name, sql| name if sql.to_s.match?(/\ACREATE VIRTUAL TABLE/i) }.to_set
        stats = statistics(db, names)
        names.each_with_object({}) do |(table, _), sizes|
          next if table.start_with?("sqlite_") || virtual.include?(table)

          base = table.sub(SHADOW, "")
          shadow = base != table && virtual.include?(base)
          # a full-text index's block and term tables key by encoded ids,
          # not rows: only its per-document table counts by rowid
          next if shadow && !table.end_with?("_docsize")

          rows = stats[table] || rows_of(db, table)
          name = shadow ? base : table
          sizes[name] = [sizes[name].to_i, rows].max
        end
      rescue SQLite3::Exception
        {}
      ensure
        db&.close
      end

      def statistics(db, names)
        return {} unless names.any? { |name, _| name == "sqlite_stat1" }

        db.execute("SELECT tbl, stat FROM sqlite_stat1").each_with_object({}) do |(table, stat), out|
          out[table] = [out[table].to_i, stat.to_s.split.first.to_i].max
        end
      end

      # A table's rows counted up to the threshold and no further (a
      # table that reaches it is large; how much larger is not read).
      def rows_of(db, table)
        @counted << table
        quoted = table.gsub('"', '""')
        db.get_first_value("SELECT count(*) FROM (SELECT 1 FROM \"#{quoted}\" LIMIT #{@threshold})").to_i
      rescue SQLite3::Exception
        0
      end

      def sized(finding)
        table = finding.rule[/\Afull scan of (\S+)/, 1]
        return finding.to_s unless table && (rows = large_tables[table])

        size = @counted.include?(table) ? "#{rows} rows or more" : "about #{rows} rows"
        finding.to_s.sub("full scan of #{table}", "full scan of #{table} (#{size})")
      end

      def declared(probe, run)
        entry = @budget.surfaces.fetch(probe.surface)
        scanned = run.statements.flat_map { |statement| PlanCensus.full_scans(statement) }.to_set
        Array(entry["scans"]).filter_map do |row|
          "#{row['table']} — #{row['reason']}#{' (to mend)' if row['mend']}" if scanned.include?(row["table"])
        end
      end
    end
  end
end
