# frozen_string_literal: true

require "sqlite3"
require "stringio"
require "tmpdir"
require "yaml"
require_relative "../errors"

module Nabu
  module Ops
    # The time budgets as structure, not seconds. A reader command is run
    # with every SQL statement it prepares captured on the SQLite3 seam
    # (Database#prepare, which every Sequel query and every raw execute
    # passes through) and each statement's EXPLAIN QUERY PLAN read on the
    # same connection, at the moment it is prepared. Two things are then
    # read off the capture, neither of them a clock:
    #
    # 1. a full scan of a LARGE table (`SCAN t`, a covering-index scan
    #    included: it still reads every row; a virtual table with no
    #    constraint) — the shape of the status tool's 46 seconds;
    # 2. the statement count and plan list, compared between the fixture
    #    library and the same library enlarged four-fold — a query per
    #    row grows with the rows, a bounded command does not.
    #
    # Nothing is timed, so a loaded machine cannot make it flake. The
    # surfaces, their probes and the declared exceptions live in
    # config/plan_budgets.yml (Budget); the suite runs it on the shared
    # fixture library (test/plan_budgets_test.rb) and `rake plans:live`
    # reads the same plans on the live library, read-only, for the gate's
    # tooling review.
    module PlanCensus
      # A write the read-only capture refused (the live reading never
      # writes: anything but a read, a connection setting or a temporary
      # table raises here before SQLite sees it).
      class WriteRefused < Nabu::Error; end

      # One prepared statement: the database file's basename (":memory:"
      # for an unnamed one), the SQL as prepared, and the plan's detail
      # lines (nil for a statement that has no plan: PRAGMA, DDL, BEGIN).
      Statement = Data.define(:database, :sql, :plan)

      # One surface run: the captured statements, the exit status (nil
      # when the command returned normally), what it printed, and the
      # error it raised, if any.
      # +refused+: the writes a read-only run refused (the command may
      # have rescued the refusal; it is recorded all the same).
      Run = Data.define(:statements, :status, :out, :err, :error, :refused)

      EXPLAINABLE = /\A\s*(?:SELECT|WITH|INSERT|UPDATE|DELETE|REPLACE)\b/i
      WRITE = /\A\s*(?:INSERT|UPDATE|DELETE|REPLACE|CREATE|DROP|ALTER|VACUUM|ANALYZE|REINDEX)\b/i
      TEMP_CREATE = /\A\s*CREATE\s+(?:(?:TEMP|TEMPORARY)\s+(?:TABLE|VIEW|INDEX|TRIGGER)\s+
                     (?:IF\s+NOT\s+EXISTS\s+)?(?:temp\.)?|
                     VIRTUAL\s+TABLE\s+(?:IF\s+NOT\s+EXISTS\s+)?temp\.)["`\[]?(\w+)/ix
      # FROM/JOIN, the table (schema-qualified or not), its alias if any.
      FROM_JOIN = /\b(?:FROM|JOIN)\s+((?:["`\[]?\w+["`\]]?\.)?["`\[]?\w+["`\]]?)
                   (?:\s+(?:AS\s+)?["`\[]?(\w+)["`\]]?)?/ix
      TEMP_TARGET = /\A\s*(?:INSERT(?:\s+OR\s+\w+)?\s+INTO|REPLACE\s+INTO|UPDATE|DELETE\s+FROM|DROP\s+TABLE
                     (?:\s+IF\s+EXISTS)?)\s+(?:temp\.)?["`\[]?(\w+)/ix
      # The pragmas that write: a checkpoint, an optimize (writes the
      # statistics), a stamp, a journal switch away from WAL. Every other
      # pragma is a read or a connection setting (Store.connect's own).
      WRITING_PRAGMA = /\A\s*PRAGMA\b.*(?:wal_checkpoint|optimize|incremental_vacuum|user_version\s*=|
                        application_id\s*=|journal_mode\s*=\s*'?(?:delete|truncate|persist|memory|off))/ix
      ACCESS = /\A(SCAN|SEARCH) (\S+)(.*)\z/
      # Sequel's empty IN list, `(1 = 0)`, as the whole filter or its last
      # conjunct: the statement can match no row and reads none.
      NEVER = /(?:WHERE\s+\(1 = 0\)|AND\s+\(1 = 0\)\))\s*\z/i
      # One table, no filter, no order, no grouping, a limit: reads at
      # most the limit's rows.
      BOUNDED = /\ASELECT\s+(?:(?!\b(?:WHERE|JOIN|ORDER|GROUP|UNION|count|sum|min|max)\b).)*?\s+FROM\s+\S+\s+
                 LIMIT\s+\d+\s*\z/imx
      VIRTUAL = /VIRTUAL TABLE INDEX (\d+):(\S*)/
      # Keywords that can follow a table name and are not its alias.
      NOT_ALIAS = %w[
        where on using join left right inner outer cross natural group order limit union except intersect
        as indexed not set values select window having
      ].freeze

      # The hook prepended to SQLite3::Database. Inert unless a capture is
      # running; the plan read itself is not captured (re-entrancy flag).
      module Hook
        def prepare(sql, ...)
          PlanCensus.observe(self, sql) if PlanCensus.capturing? && !Thread.current[:nabu_plan_census_inside]
          super
        end
      end

      @mutex = Mutex.new
      @capture = nil

      class << self
        def capturing? = !@capture.nil?

        # Capture every statement prepared inside the block. +read_only+:
        # refuse writes (WriteRefused) instead of letting them through.
        # Returns [statements, block value].
        def capture(read_only: false)
          install!
          @mutex.synchronize do
            raise Nabu::Error, "a plan capture is already running" if @capture

            @capture = { statements: [], refused: [], read_only: read_only, temp: Set.new, lock: Mutex.new }
          end
          begin
            value = yield
            [@capture[:statements].dup, value, @capture[:refused].dup]
          ensure
            @capture = nil
          end
        end

        # Run one CLI argv inside a capture, its output kept apart.
        # +cli+ is the Thor class (Nabu::CLI); an error is kept, not raised.
        # An export that writes files (a table, a stratified sample) is
        # pointed at a temporary folder of its own, removed afterwards: the
        # read-only capture refuses SQL writes only, and a probe must never
        # write into the checkout's exports/.
        def run(argv, cli:, read_only: false)
          return run_captured(argv, cli: cli, read_only: read_only) unless writes_files?(argv)

          Dir.mktmpdir("nabu-plans-live") do |dir|
            run_captured(argv + ["--out", dir], cli: cli, read_only: read_only)
          end
        end

        # An `export` probe that would write under exports/: a table
        # command, or the passage sample (--stratum); the passage stream
        # writes to stdout. A probe naming its own --out keeps it.
        def writes_files?(argv)
          args = argv.map(&:to_s)
          return false unless args.first == "export" && !args.include?("--out")

          args[1] != "passages" || args.include?("--stratum")
        end

        def run_captured(argv, cli:, read_only:)
          out = StringIO.new(String.new(encoding: Encoding::UTF_8))
          err = StringIO.new(String.new(encoding: Encoding::UTF_8))
          status = nil
          error = nil
          statements, _, refused = capture(read_only: read_only) do
            old_out = $stdout
            old_err = $stderr
            $stdout = out
            $stderr = err
            begin
              # ARGV is UTF-8; a word assembled elsewhere (Shellwords) may
              # come binary when it is all ASCII.
              cli.start(argv.map { |arg| arg.to_s.dup.force_encoding(Encoding::UTF_8) })
            rescue SystemExit => e
              status = e.status
            rescue Nabu::Error, Sequel::Error, SQLite3::Exception => e
              error = e
            ensure
              $stdout = old_out
              $stderr = old_err
            end
          end
          Run.new(statements: statements, status: status, out: out.string, err: err.string, error: error,
                  refused: refused)
        end

        def observe(conn, sql)
          capture = @capture or return
          text = sql.to_s
          database = database_name(conn)
          guard!(capture, text, scratch: database == ":memory:") if capture[:read_only]
          plan = EXPLAINABLE.match?(text) ? explain(conn, text) : nil
          statement = Statement.new(database: database, sql: text, plan: plan)
          capture[:lock].synchronize { capture[:statements] << statement }
        end

        # The tables a statement reads whole: each `SCAN` line of its plan
        # resolved through the statement's aliases to a table name; a
        # virtual table counts only when scanned with no constraint, and a
        # bare limited read of one table (Sequel's table probe, a column
        # read) is bounded and no scan.
        def full_scans(statement)
          sql = statement.sql.strip
          return [] if statement.plan.nil? || BOUNDED.match?(sql) || NEVER.match?(sql)

          accesses(statement).filter_map { |kind, table| table if kind == "SCAN" }
        end

        # The plan's skeleton: "SCAN t" / "SEARCH t" per table read, sorted
        # and unique — the access pattern without the index chosen or the
        # sorter lines, so two plans that reach the same tables the same
        # way compare equal.
        def skeleton(statement)
          return [] unless statement.plan

          accesses(statement).map { |kind, table| "#{kind} #{table}" }.uniq.sort
        end

        # [[kind, table]] for every SCAN/SEARCH line of the plan.
        def accesses(statement)
          aliases = alias_map(statement.sql)
          # a view or subquery read as a co-routine or materialized: its
          # SCAN walks the view's own rows, not a table
          derived = statement.plan.filter_map { |detail| detail[/\A(?:CO-ROUTINE|MATERIALIZE) (\S+)/, 1] }
          statement.plan.filter_map do |detail|
            match = ACCESS.match(detail) or next
            next if match[1] == "SCAN" && derived.include?(match[2])

            kind = match[1]
            if (virtual = VIRTUAL.match(match[3])) && !(virtual[1] == "0" && virtual[2].empty?)
              kind = "SEARCH"
            end
            [kind, aliases.fetch(match[2].downcase, match[2])]
          end
        end

        # alias => table, from every FROM/JOIN of the statement.
        def alias_map(sql)
          map = {}
          sql.scan(FROM_JOIN) do
            table = Regexp.last_match(1).split(".").last.delete("\"`[]")
            name = Regexp.last_match(2)
            map[table.downcase] = table
            map[name.downcase] = table if name && !NOT_ALIAS.include?(name.downcase)
          end
          map
        end

        # A statement's comparable shape: its database and its SQL with the
        # literals and list lengths folded, so the same query with other
        # values or a longer IN list is the same shape, and a query per row
        # is a repeated one.
        def shape(statement)
          sql = statement.sql.gsub(/'(?:[^']|'')*'/, "?")
                         .gsub(/\b\d+(?:\.\d+)?\b/, "?")
                         .gsub(/\(\s*\?(?:\s*,\s*\?)*\s*\)/, "(?…)")
                         .gsub(/\s+/, " ").strip
          [statement.database, sql]
        end

        # shape => count, over a run's statements.
        def tally(statements)
          statements.each_with_object(Hash.new(0)) { |statement, counts| counts[shape(statement)] += 1 }
        end

        # The shapes run MORE often on the larger library (small, large):
        # [[shape, small_count, large_count], ...]. Fewer is no fault — a
        # bounded command saturates sooner on more rows — and one run of a
        # statement the smaller library never reached is a branch taken,
        # not a repeat (its plan is read like any other).
        def growth(small, large)
          a = tally(small)
          b = tally(large)
          b.filter_map { |key, count| [key, a[key], count] if count > a[key] && (a[key].positive? || count > 1) }
        end

        # The shapes run on both libraries whose plan skeletons differ:
        # [[shape, small_skeletons, large_skeletons], ...].
        def plan_flips(small, large)
          a = skeletons(small)
          b = skeletons(large)
          (a.keys & b.keys).filter_map { |key| [key, a[key], b[key]] unless a[key] == b[key] }
        end

        def skeletons(statements)
          statements.each_with_object({}) do |statement, map|
            (map[shape(statement)] ||= Set.new) << skeleton(statement)
          end
        end

        private

        def install!
          return if SQLite3::Database.ancestors.include?(Hook)

          SQLite3::Database.prepend(Hook)
        end

        def explain(conn, sql)
          Thread.current[:nabu_plan_census_inside] = true
          conn.execute("EXPLAIN QUERY PLAN #{sql}").map { |row| row[3] }
        rescue SQLite3::Exception => e
          ["UNEXPLAINED #{e.message}"]
        ensure
          Thread.current[:nabu_plan_census_inside] = false
        end

        def database_name(conn)
          name = conn.filename("main").to_s
          name.empty? ? ":memory:" : File.basename(name)
        rescue SQLite3::Exception
          "?"
        end

        # +scratch+: the connection's main database is in memory (a
        # tokenizer's helper, a sort buffer) — nothing there reaches disk.
        def guard!(capture, sql, scratch: false)
          return if scratch

          if (temp = TEMP_CREATE.match(sql))
            capture[:temp] << temp[1].downcase
            return
          end
          refuse!(capture, sql) if WRITING_PRAGMA.match?(sql)
          return unless WRITE.match?(sql)

          target = TEMP_TARGET.match(sql)
          return if target && capture[:temp].include?(target[1].downcase)

          refuse!(capture, sql)
        end

        def refuse!(capture, sql)
          line = sql.strip.gsub(/\s+/, " ")[0, 160]
          capture[:lock].synchronize { capture[:refused] << line }
          raise WriteRefused, "refused (read-only reading): #{line}"
        end
      end
    end
  end
end
