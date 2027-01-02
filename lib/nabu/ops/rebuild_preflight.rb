# frozen_string_literal: true

require "time"
require "yaml"

require_relative "../eta"
require_relative "../shell"
require_relative "../rebuild_profile"
require_relative "../store/stage_timings"
require_relative "../store/rebuild_runs"
require_relative "../store/lanes"
require_relative "../catalog_write_lock"
require_relative "../fetch_lock"
require_relative "run_admission"
require_relative "db_snapshot"
require_relative "silver_lemma_stages"

module Nabu
  module Ops
    # The full rebuild's BEFORE half: what `nabu rebuild` announces — and,
    # on `--dry-run`, only announces — before it drops anything.
    #
    # Three findings, each read from evidence this box already holds:
    #
    # - THE PRICE. One row per stage the run will execute, in run order:
    #   every replayable source's load, then the corpus stages the
    #   profiler times (RebuildProfile::CORPUS_STAGE_LABELS), each priced
    #   from the LATEST stage_timings row the ledger holds for it (kind
    #   "rebuild" — the same rows the run's own stage announcements read).
    #   A source load is priced from its LATEST FULL load: the rebuild row,
    #   unless a sync after it loaded at least as many documents as that
    #   rebuild row (its run's added + updated — a full re-parse, a grown
    #   crawl's big load), which then prices it, labelled (a no-change
    #   re-sync or a crawl's small slice never does: it would underprice a
    #   fresh load). A source load without a rebuild row (a source added
    #   since the last full rebuild) takes its heaviest sync load row as a
    #   labelled first estimate. A stage with neither is listed UNPRICED, never guessed;
    #   the total sums the priced stages and says how many are not in it,
    #   and how many of those in it are sync-row estimates. Beside it,
    #   the wall time of the last COMPLETED full run (rebuild_runs) — the
    #   cross-check a summed estimate cannot give (stage gaps, the small
    #   unprofiled stages).
    # - THE DISK. The rebuild is DROP-FIRST, not shadow/swap-in: it
    #   deletes the catalog and the fulltext family (main file + lane
    #   files, each with its sidecars) and then writes fresh ones. The
    #   fresh build's size is priced by the files it replaces, times
    #   DISK_HEADROOM. Available = free space now + the bytes the drop
    #   frees — but a dropped file some process still holds open (a
    #   long-lived `nabu mcp` reader) keeps its blocks until that process
    #   lets go, so when the run DEPENDS on those freed bytes the holders
    #   are probed (lsof) and their files do not count as freed. A box
    #   with no database (a fresh clone holding a received copy) replaces
    #   nothing, so the build is ESTIMATED instead (Fresh): the carried
    #   record's figure of the reference box's databases, else its
    #   canonical trees — or canonical/ here — times CANONICAL_RATIO.
    # - THE WRITERS. Anything that would write the catalog or the
    #   canonical tree under the run: the catalog write window held (a
    #   sync's load, an index refresh, the diet — CatalogWriteLock), a
    #   fetch lock held (a fetching sync or a trickle runner — FetchLock),
    #   or a writer process in the process table (a sync between its
    #   windows, another rebuild, an index refresh/maintain — of THIS
    #   library: the table is the whole machine's, and a writer running
    #   from another checkout, whose db/ is not this one, is named without
    #   blocking; one whose checkout cannot be told blocks) — plus any live
    #   side-store run card (local/runs/: vectors, lemma shelf, reuse),
    #   which no lock or process pattern names. Probes are non-blocking and
    #   release at once; nothing is created. Each writer is classed for the
    #   overlap table (Ops::RunAdmission), whose rebuild row decides
    #   whether it blocks: everything but fetch-only work does.
    #
    # A writer, or a disk shortfall even before headroom, is a BLOCKER:
    # the real run refuses before the drop. Inside the headroom is a
    # warning. READ-ONLY by construction: the ledger is read, locks are
    # probed (shared, non-blocking, released), files are stat'ed.
    class RebuildPreflight
      # const: the fresh build's size over the files it replaces — the
      # replaced files are the best predictor this box has (same corpus,
      # same code); the margin covers the WAL a batched bulk load carries
      # and growth since the last build. A declared margin, not a
      # measurement — so only a shortfall BEFORE it refuses.
      DISK_HEADROOM = 1.25

      # The databases a rebuild writes over the canonical bytes it reads —
      # the fresh-box estimate when no carried record names the reference
      # box's database size. MEASURED 2026-12-10 on the reference box:
      # catalog + fulltext family with sidecars 272 GiB over canonical/
      # 188 GiB = 1.44; rounded up, a declared ratio like the headroom.
      CANONICAL_RATIO = 1.5

      # The record an export writes and a whole receive restores beside
      # db/ (Reconstruction::Transfer::MANIFEST_FILE — named here, not
      # required, so the preflight stays free of the transfer code).
      RECORD_FILE = "reconstruction-manifest.yml"

      # Process-table writers: sync, a non-dry rebuild, an index refresh or
      # maintain pass (the commands that write db/ or canonical/).
      WRITER_COMMAND = %r{(?:\A|[\s/])nabu\s+(?:sync|rebuild|index\s+(?:refresh|maintain))\b}
      DRY_RUN = /--dry-run\b/

      # The library's own reader servers: the commands that hold the
      # catalog and the fulltext files open for as long as they run, and
      # that a rebuild may stop (Ops::ReaderStop) — never anything else.
      READER_COMMAND = %r{(?:\A|[\s/])nabu\s+(?:server|mcp)\b}
      # What the refusal says when stopping the library's own readers is
      # what frees the disk: the rebuild does it by default (a refusal of
      # this kind is met only under --keep-readers or in a dry run).
      STOP_READERS = "a plain `nabu rebuild` stops them itself and starts the servers again at its end " \
                     "(--keep-readers refuses instead)"

      # +corpus+: a corpus stage (scope "corpus") vs a source's load — kept
      # as its own member so a source slugged "corpus" cannot pass for one.
      # +basis+: :rebuild (the stage's own rebuild row), :full_sync (a sync
      # after that row that loaded at least as much — the latest full
      # load), :sync (a first estimate for a source never rebuilt — its
      # heaviest sync load row) or nil (unpriced). +rows+: the basis row's
      # work size, when it recorded one.
      # A silver-lemma projection stage (Ops::SilverLemmaStages) is a
      # corpus stage the command runs after the rebuild proper; its
      # +basis+ is :standalone when a `lemma-enrich --index-only` run
      # prices it (no rebuild has projected that language yet).
      # +note+: a plain word on the stage's price (the backup: a first
      # copy, or no volume to copy to — then it costs nothing).
      Stage = Data.define(:scope, :stage, :seconds, :finished_at, :corpus, :basis, :rows, :note) do
        def initialize(scope:, stage:, seconds:, finished_at:, corpus:, basis: seconds && :rebuild, rows: nil,
                       note: nil)
          super
        end

        def label
          return "load #{scope}" unless corpus

          silver = SilverLemmaStages.language_of(stage)
          silver ? SilverLemmaStages.label(silver) : RebuildProfile::CORPUS_STAGE_LABELS.fetch(stage.to_sym, stage)
        end

        def priced? = !seconds.nil?
        # A stage that will cost nothing this run (the backup with no
        # volume to copy to): neither priced nor unpriced.
        def free? = note.to_s.include?("costs nothing")
        def estimated? = basis == :sync
        def full_sync? = basis == :full_sync
        def standalone? = basis == :standalone
      end

      LastRun = Data.define(:started_at, :seconds)

      Forecast = Data.define(:stages, :last_full) do
        def priced = stages.select(&:priced?)
        def unpriced = stages.reject { |stage| stage.priced? || stage.free? }
        def estimated = stages.select(&:estimated?)
        def from_full_sync = stages.select(&:full_sync?)
        def from_standalone = stages.select(&:standalone?)
        def total = priced.sum(&:seconds)

        # { slug => Eta::Estimate } for every priced source load — the
        # figure the run announces at each load's stage, so the log line
        # and the index watcher's OVERRUN clock read the price this
        # preflight printed (not the run's own latest-rebuild-row lookup).
        def load_etas
          stages.reject(&:corpus).select(&:priced?).to_h do |stage|
            [stage.scope, Eta::Estimate.new(seconds: stage.seconds, basis_seconds: stage.seconds,
                                            basis_rows: stage.rows)]
          end
        end
      end

      # +files+: [[path, bytes]] the rebuild drops. +pinned+: [[pid,
      # command, path]] holders of those files (probed only when needed).
      # +fresh+: the estimate of a build that replaces nothing (no database
      # on the box), nil when there are files to replace.
      Disk = Data.define(:files, :free_bytes, :pinned, :fresh) do
        def initialize(files:, free_bytes:, pinned:, fresh: nil) = super
        def drop_bytes = files.sum { |_, bytes| bytes }
        def pinned_bytes = files.select { |path, _| pinned.any? { |_, _, held| held == path } }.sum { |_, b| b }
        def available = free_bytes && (free_bytes + drop_bytes - pinned_bytes)
        # What the fresh build is priced at: what it replaces, or the estimate.
        def build_bytes = fresh ? fresh.bytes : drop_bytes
        def need = build_bytes * DISK_HEADROOM
        def short? = !available.nil? && build_bytes > available
        def tight? = !available.nil? && !short? && need > available

        # What is available at the drop once the processes +pids+ have
        # exited: a dropped file stays pinned while any OTHER holder keeps it.
        def available_without(pids)
          return nil if free_bytes.nil?

          still = files.select { |path, _| pinned.any? { |pid, _, held| held == path && !pids.include?(pid) } }
          free_bytes + drop_bytes - still.sum { |_, bytes| bytes }
        end
      end

      # A process pinning dropped files, by pid: its command line (the
      # process table's, else lsof's short name), the bytes of the dropped
      # files it holds, and whether it is one of the library's own reader
      # servers (READER_COMMAND) — the only kind the rebuild may stop.
      Holder = Data.define(:pid, :command, :bytes, :own_reader) do
        def label = "pid #{pid} (`#{command}`, holds #{RebuildPreflight.human(bytes)})"
      end

      # A build with nothing to replace, estimated: +bytes+, and +basis+ —
      # the one clause naming where the figure came from.
      Fresh = Data.define(:bytes, :basis)

      # +run_class+: the holder's resource class in the overlap table
      # (Ops::RunAdmission); +blocking+ is the table's answer for a
      # rebuild beside it — false only for fetch-only work (a trickle
      # runner only fetches), which is named in the report, never a blocker.
      Writer = Data.define(:kind, :detail, :run_class, :blocking) do
        def initialize(kind:, detail:, run_class: :catalog_writer,
                       blocking: !RunAdmission.admits_class?(starting: "rebuild", live_class: run_class))
          super
        end
      end

      # The script a writer command runs (bin/nabu, by an absolute path or
      # one relative to the process's working directory).
      SCRIPT = %r{(?:\A|/)bin/nabu\z}

      # The process table's writer commands by overlap-table class.
      PROCESS_CLASSES = { "sync" => :catalog_writer, "rebuild" => :rebuild, "index" => :index_writer }.freeze

      # +holders+: the processes pinning dropped files (Holder), probed
      # only when the run needs the freed bytes.
      Report = Data.define(:forecast, :disk, :writers, :holders) do
        def initialize(forecast:, disk:, writers:, holders: []) = super

        def blockers
          lines = writers.select(&:blocking).map { |writer| "#{writer.kind}: #{writer.detail}" }
          if disk.short?
            basis = disk.fresh ? "estimated: #{disk.fresh.basis}" : "what it replaces"
            lines << "disk: the fresh build needs ≈ #{RebuildPreflight.human(disk.build_bytes)} (#{basis}) " \
                     "but only #{RebuildPreflight.human(disk.available)} is available at the drop#{pinning_remedy}"
          end
          lines
        end

        def blocked? = !blockers.empty?

        # The library's own readers whose exit alone clears the run: the
        # disk is short, nothing else blocks, and with them stopped the
        # build fits. Empty otherwise — the rebuild then offers nothing.
        def readers_to_stop
          return [] unless disk.short? && writers.none?(&:blocking)

          readers = holders.select(&:own_reader)
          return [] if readers.empty?

          disk.available_without(readers.map(&:pid)).to_i >= disk.build_bytes ? readers : []
        end

        private

        # The cause and the remedy, when processes pin dropped files: who
        # holds them, what is available once they stop, and the one command
        # that frees it — the rebuild's own stop for the library's readers,
        # a plain kill when any other process is among them.
        def pinning_remedy
          return "" if holders.empty?

          after = disk.available_without(holders.map(&:pid))
          remedy = readers_to_stop.any? ? STOP_READERS : "run `kill #{holders.map(&:pid).join(' ')}`"
          " — #{RebuildPreflight.human(disk.pinned_bytes)} of the dropped files stay pinned by " \
            "#{holders.map(&:label).join(' and ')}; with them stopped " \
            "#{RebuildPreflight.human(after)} is available at the drop: #{remedy}"
        end
      end

      def self.human(bytes) = DbSnapshot.human(bytes.to_i)

      # +slugs+: the replayable sources in run order (Rebuild#plan's
      # :replay items). +ledger+: the history ledger, nil on a fresh box.
      # The seams (+free_bytes+, +holders+, +ps_output+) default to the
      # real probes; tests hand in their own.
      # +live_runs+: the live run cards (RunCards#live) — the writers no
      # lock or process pattern names (side-store runs) come from them.
      # +record_path+: a carried transfer record, read only when the box has
      # no database to replace (the fresh-box estimate, Fresh).
      # +silver_languages+: the local-lemmas shelf's lanes, each projected
      # as a stage at the run's end (Ops::SilverLemmaStages).
      def initialize(db_dir:, catalog_path:, fulltext_path:, canonical_dir:, slugs:, ledger: nil, trickle_dir: nil,
                     free_bytes: method(:df_free_bytes), holders: RebuildPreflight.method(:lsof_holders),
                     ps_output: -> { GitHooks.ps_output }, own_pids: [Process.pid, Process.ppid],
                     live_runs: -> { [] }, record_path: nil, cwd_of: GitHooks.method(:process_cwd),
                     silver_languages: [], backup_target: nil,
                     backup_mounted: ->(target) { Backup::MountGuard.mounted?(target) })
        @silver_languages = silver_languages
        @backup_target = backup_target
        @backup_mounted = backup_mounted
        @cwd_of = cwd_of
        @record_path = record_path
        @live_runs = live_runs
        @db_dir = db_dir
        @catalog_path = catalog_path
        @fulltext_path = fulltext_path
        @canonical_dir = canonical_dir
        @slugs = slugs
        @ledger = ledger
        @trickle_dir = trickle_dir
        @free_bytes = free_bytes
        @holders = holders
        @ps_output = ps_output
        @own_pids = own_pids
      end

      def report
        disk = self.disk
        Report.new(forecast: forecast, disk: disk, writers: writers, holders: holders(disk))
      end

      # -- the price ------------------------------------------------------------

      def forecast
        loads = @slugs.map { |slug| stage_row(slug, "load", corpus: false) }
        corpus = RebuildProfile::CORPUS_STAGE_LABELS.keys.map { |stage| stage_row("corpus", stage.to_s, corpus: true) }
        silver = @silver_languages.map { |language| silver_row(language) }
        # In run order: the shelf's lanes are projected right after the
        # links stage, before the form tables and the planner statistics.
        at = corpus.index { |stage| stage.stage == "links" }
        corpus = at ? corpus.insert(at + 1, *silver) : corpus + silver
        Forecast.new(stages: loads + corpus, last_full: last_full)
      end

      # A silver projection stage: its latest rebuild row, else the latest
      # standalone `lemma-enrich --index-only` run of that language (a
      # labelled estimate), else unpriced.
      def silver_row(language)
        name = SilverLemmaStages.stage(language)
        rebuild = Store::StageTimings.last(@ledger, kind: "rebuild", scope: "corpus", stage: name)
        row = rebuild || SilverLemmaStages.standalone_row(@ledger, language)
        Stage.new(scope: "corpus", stage: name, seconds: row && row[:seconds].to_f,
                  finished_at: row && row[:finished_at], corpus: true, rows: row && row[:rows],
                  basis: row && (rebuild ? :rebuild : :standalone))
      end

      # The backup stage, said plainly: with no target or no mounted
      # volume it is one line and costs nothing; a box whose backup never
      # ran makes a first copy, unpriced.
      def backup_row
        row = Store::StageTimings.last(@ledger, kind: "rebuild", scope: "corpus", stage: "backup")
        note = if @backup_target.nil? then "no backup target configured — one line, costs nothing"
               elsif !@backup_mounted.call(@backup_target)
                 "the backup volume is not mounted — one line, costs nothing"
               elsif row.nil? && !backup_on_record? then "first copy, unpriced"
               end
        seconds = note&.include?("costs nothing") ? nil : row && row[:seconds].to_f
        Stage.new(scope: "corpus", stage: "backup", seconds: seconds, finished_at: row && row[:finished_at],
                  corpus: true, note: note)
      end

      # The verification stage, with what prices it: the last rebuild's
      # own verify stage, or nothing yet (`rake rebuild:verify` by hand
      # records no time; this run's stage prices the next).
      def verify_row
        row = Store::StageTimings.last(@ledger, kind: "rebuild", scope: "corpus", stage: "verify")
        note = if row then "the last rebuild's verify stage, #{row[:finished_at].to_s[0, 10]}"
               else
                 "unpriced: no rebuild has run it as a stage yet and `rake rebuild:verify` by hand records no " \
                   "time — this run's stage prices the next"
               end
        Stage.new(scope: "corpus", stage: "verify", seconds: row && row[:seconds].to_f,
                  finished_at: row && row[:finished_at], corpus: true, note: note)
      end

      def backup_on_record?
        Store::BackupRuns.table?(@ledger) && !@ledger[Store::BackupRuns::TABLE].where(verified: true).empty?
      rescue Sequel::DatabaseError
        false
      end

      def stage_row(scope, stage, corpus:)
        return backup_row if corpus && stage == "backup"
        return verify_row if corpus && stage == "verify"

        row = Store::StageTimings.last(@ledger, kind: "rebuild", scope: scope, stage: stage)
        return sync_estimate(scope) if row.nil? && !corpus

        full = (later_full_sync(scope, row) unless corpus)
        return full if full

        Stage.new(scope: scope, stage: stage, seconds: row && row[:seconds].to_f, finished_at: row && row[:finished_at],
                  corpus: corpus, rows: row && row[:rows])
      end

      # The latest sync load row recorded AFTER +rebuild_row+ whose run
      # loaded at least as many documents as that rebuild row did (added +
      # updated; the sync row's own work size when the rebuild row has
      # none) — a full load — as a :full_sync Stage, or nil. A load row is
      # matched to the sync run whose window holds it (the ledger's runs;
      # both tables hold the writer's local wall time).
      def later_full_sync(slug, rebuild_row)
        return nil unless @ledger.table_exists?(:runs)

        @ledger[Store::StageTimings::TABLE].where(kind: "sync", scope: slug, stage: "load")
                                           .where { finished_at > rebuild_row[:finished_at] }
                                           .order(Sequel.desc(:id)).each do |row|
          loaded = sync_run_loaded(slug, row[:finished_at])
          floor = rebuild_row[:rows] || row[:rows]
          next unless loaded && floor && loaded >= floor

          return Stage.new(scope: slug, stage: "load", seconds: row[:seconds].to_f, finished_at: row[:finished_at],
                           corpus: false, basis: :full_sync, rows: row[:rows])
        end
        nil
      end

      # added + updated of the sync run of +slug+ running at +at+, or nil.
      def sync_run_loaded(slug, at)
        run = @ledger[:runs].where(source_slug: slug, kind: "sync")
                            .where { (started_at <= at) & Sequel.|({ finished_at: nil }, finished_at >= at) }
                            .order(Sequel.desc(:id)).select(:added, :updated).first
        run && (run[:added].to_i + run[:updated].to_i)
      end

      # A source added since the last full rebuild has no rebuild load row.
      # Its first estimate is its HEAVIEST sync load row: a rebuild's load
      # is a fresh, full one — the first sync's — while a later no-change
      # sync skips every unchanged document in seconds and would underprice
      # it. Labelled as an estimate; unpriced when it never synced either.
      def sync_estimate(slug)
        row = if Store::StageTimings.table?(@ledger)
                @ledger[Store::StageTimings::TABLE].where(kind: "sync", scope: slug, stage: "load")
                                                   .order(Sequel.desc(:seconds)).select(:seconds, :finished_at).first
              end
        Stage.new(scope: slug, stage: "load", seconds: row && row[:seconds].to_f, finished_at: row && row[:finished_at],
                  corpus: false, basis: row && :sync)
      end

      def last_full
        return nil unless Store::RebuildRuns.table?(@ledger)

        row = @ledger[Store::RebuildRuns::TABLE].where(mode: "full").exclude(completed_at: nil)
                                                .order(Sequel.desc(:id)).first
        return nil if row.nil?

        started = Time.iso8601(row[:started_at].to_s)
        LastRun.new(started_at: started, seconds: Time.iso8601(row[:completed_at].to_s) - started)
      end

      # -- the disk ---------------------------------------------------------------

      def dropped_paths = self.class.dropped_paths(catalog_path: @catalog_path, fulltext_path: @fulltext_path)

      # The catalog and the fulltext family, each with its sidecars — the
      # files a full rebuild deletes and writes anew.
      def self.dropped_paths(catalog_path:, fulltext_path:)
        [catalog_path, fulltext_path, *Store::Lanes.paths_for(fulltext_path)]
          .flat_map { |path| [path, "#{path}-wal", "#{path}-shm"] }
      end

      # The bytes those files hold now — the figure an export records as
      # the reference box's databases (the receiver's fresh-box estimate).
      def self.database_bytes(catalog_path:, fulltext_path:)
        dropped_paths(catalog_path: catalog_path, fulltext_path: fulltext_path)
          .select { |path| File.file?(path) }.sum { |path| File.size(path) }
      end

      def disk
        files = dropped_paths.select { |path| File.file?(path) }.map { |path| [path, File.size(path)] }
        free = @free_bytes.call(@db_dir)
        drop = files.sum { |_, bytes| bytes }
        fresh = drop.zero? ? self.class.fresh_estimate(record: read_record, canonical_dir: @canonical_dir) : nil
        # Holders matter only when the run needs the freed bytes: free
        # space alone covering the build makes pinning irrelevant.
        pinned = free.nil? || free >= drop * DISK_HEADROOM ? [] : @holders.call(files.map(&:first))
        Disk.new(files: files, free_bytes: free, pinned: pinned, fresh: fresh)
      end

      # The build a box with no database faces, estimated (Fresh): the
      # record's figure of the reference box's databases; else the
      # canonical trees the record lists, times CANONICAL_RATIO; else
      # canonical/ here (one du), times the same ratio. +record+: a
      # parsed transfer record or nil. Shared with the whole receive's
      # disk check (the copy and this build must both fit).
      def self.fresh_estimate(record:, canonical_dir:)
        db = record.is_a?(Hash) ? record.dig("db", "bytes") : nil
        if db.to_i.positive?
          return Fresh.new(bytes: db.to_i, basis: "the carried record: the reference box's databases")
        end

        trees = record.is_a?(Hash) ? canonical_tree_bytes(record) : 0
        if trees.positive?
          return Fresh.new(bytes: (trees * CANONICAL_RATIO).round,
                           basis: "the canonical trees the carried record lists × #{CANONICAL_RATIO}, " \
                                  "the measured databases-over-canonical ratio")
        end

        Fresh.new(bytes: (du_bytes(canonical_dir) * CANONICAL_RATIO).round,
                  basis: "canonical/ here × #{CANONICAL_RATIO}, the measured databases-over-canonical ratio")
      end

      # The bytes of a record's whole canonical trees (canonical/SLUG,
      # never an attic subtree — it lies inside its tree when both ride).
      def self.canonical_tree_bytes(record)
        Array(record["trees"]).select { |tree| tree["path"].to_s.match?(%r{\Acanonical/[^/]+\z}) }
                              .sum { |tree| tree["bytes"].to_i }
      end
      private_class_method :canonical_tree_bytes

      def self.du_bytes(dir)
        return 0 unless File.directory?(dir)

        Shell.run("du", "-sk", dir).to_i * 1024
      rescue Shell::Error
        0
      end
      private_class_method :du_bytes

      def read_record
        return nil unless @record_path && File.file?(@record_path)

        YAML.safe_load_file(@record_path)
      rescue Psych::Exception
        nil
      end

      # The processes pinning +disk+'s dropped files, one Holder per pid,
      # each named by its process-table command line (lsof's short name
      # when the table lacks it). This run's own process is never one to
      # stop: it lets go of its handles at the drop.
      def holders(disk)
        return [] if disk.pinned.empty?

        table = process_table
        sizes = disk.files.to_h
        disk.pinned.group_by(&:first).map do |pid, rows|
          command = table.fetch(pid, rows.first[1].to_s)
          Holder.new(pid: pid, command: command_words(command),
                     bytes: rows.map(&:last).uniq.sum { |path| sizes.fetch(path, 0) },
                     own_reader: command.match?(READER_COMMAND) && !@own_pids.include?(pid))
        end
      end

      def process_table
        @ps_output.call.to_s.each_line.to_h do |line|
          pid, command = line.strip.split(/\s+/, 2)
          [pid.to_i, command.to_s]
        end
      end

      # The words a reader knows a command by: from `nabu` on for the
      # library's own commands (`nabu server --port 8790`), else the whole
      # command line, cut at 60 characters.
      def command_words(command)
        words = command[%r{(?<=\A|[\s/])nabu\s+\S.*\z}] || command
        words.length > 60 ? "#{words[0, 59]}…" : words
      end

      # Available bytes on the volume holding +dir+ (`df -k`, asked of its
      # nearest existing ancestor — a fresh box has no db/ yet), nil when
      # unreadable.
      def df_free_bytes(dir)
        dir = File.dirname(dir) until File.directory?(dir) || File.dirname(dir) == dir
        line = Shell.run("df", "-k", dir).lines[1].to_s.split
        line[3] && (Integer(line[3]) * 1024)
      rescue Shell::Error, ArgumentError
        nil
      end

      # [[pid, command, path]] of processes holding any of +paths+ open.
      # One lsof per path: lsof exits 1 for a name nobody holds, and a
      # multi-name call would drop the holders of the others with it.
      # Shared with DbSnapshot.restore!'s open-handle refusal.
      def self.lsof_holders(paths)
        paths.flat_map do |path|
          Shell.run("lsof", "-nP", "-Fpc", "--", path).then { |out| holder_rows(out, path) }
        rescue Shell::Error
          []
        end
      end

      def self.holder_rows(output, path)
        rows = []
        output.each_line do |line|
          case line[0]
          when "p" then rows << [line[1..].to_i, nil, path]
          when "c" then rows[-1] = [rows[-1][0], line[1..].strip, path] if rows.any?
          end
        end
        rows
      end

      # -- the writers ------------------------------------------------------------

      def writers
        write_window + fetch_locks + writer_processes + card_writers
      end

      # Live run cards of the classes no probe above can see (side-store
      # runs: vectors, the lemma shelf, reuse postings), each judged by the
      # overlap table. Crawl, catalog, index and rebuild cards are already
      # named by the fetch locks, the write window and the process table.
      def card_writers
        @live_runs.call.filter_map do |card|
          run_class = RunAdmission::CLASSES[card.kind]
          next unless run_class == :side_store

          Writer.new(kind: "run card", detail: RunAdmission::LiveRun.from_card(card).describe, run_class: run_class)
        end
      end

      def write_window
        path = File.join(@db_dir, CatalogWriteLock::FILENAME)
        return [] if held_by(path).nil?

        slug, pid, since = File.read(path).to_s.split
        held = since ? ", held #{[Time.now.to_i - since.to_i, 0].max}s" : ""
        [Writer.new(kind: "catalog write window", detail: "held by #{slug || 'another writer'}" \
                                                          "#{" (pid #{pid}#{held})" if pid}")]
      rescue SystemCallError
        []
      end

      def fetch_locks
        Dir.glob(File.join(@canonical_dir, FetchLock::LOCKS_DIRNAME, "*.lock")).filter_map do |path|
          next if held_by(path).nil?

          pid = File.read(path).to_s.strip
          slug = File.basename(path, ".lock")
          next trickle_writer(slug, pid) if trickle_runner?(slug, pid)

          Writer.new(kind: "fetch lock", detail: "#{File.basename(path, '.lock')} is being fetched " \
                                                 "(a sync or trickle runner#{", pid #{pid}" unless pid.empty?})")
        rescue SystemCallError
          nil
        end
      end

      # A trickle runner (Ops::Trickle) holds its source's fetch lock for the
      # whole drain — days — but only crawls into canonical/, never loads.
      # It is recognised by its own pidfile naming the lock's holder; a
      # fetching SYNC has no such pidfile and stays a blocker (it loads).
      def trickle_runner?(slug, pid)
        return false if @trickle_dir.nil? || pid.empty?

        File.read(File.join(@trickle_dir, "#{slug}.pid")).to_s.strip == pid
      rescue SystemCallError
        false
      end

      def trickle_writer(slug, pid)
        Writer.new(kind: "trickle crawl", run_class: :fetch_only,
                   detail: "#{slug} is being crawled by its trickle runner (pid #{pid}) — it only fetches, never " \
                           "loads, so it does not block; the rebuild loads what is held when it reaches #{slug}, " \
                           "and later arrivals land at that source's next sync")
      end

      # true when another process holds an exclusive flock on +path+ (a
      # SHARED non-blocking probe, released at once); nil when the file is
      # absent or free. Never creates the file.
      def held_by(path)
        return nil unless File.file?(path)

        File.open(path, File::RDONLY) do |file|
          return true unless file.flock(File::LOCK_SH | File::LOCK_NB)

          file.flock(File::LOCK_UN)
          nil
        end
      end

      def writer_processes
        @ps_output.call.to_s.each_line.filter_map do |line|
          pid, command = line.strip.split(/\s+/, 2)
          next unless command && pid.to_i.positive? && command.match?(WRITER_COMMAND)
          next if command.match?(DRY_RUN) || @own_pids.include?(pid.to_i)

          verb = command.match(WRITER_COMMAND).to_s[/(sync|rebuild|index)/, 1]
          detail = "pid #{pid}: #{command[0, 100]}"
          checkout = writer_checkout(pid, command)
          next other_checkout_writer(detail, checkout) unless this_library?(checkout)

          Writer.new(kind: "writer process", detail: detail, run_class: PROCESS_CLASSES.fetch(verb))
        end
      end

      # The checkout a writer process runs from: the tree its bin/nabu
      # lives in — an absolute script path, or a relative one read against
      # the process's working directory. nil when it cannot be told (no
      # script path in the command, an unreadable working directory).
      def writer_checkout(pid, command)
        script = command.split(/\s+/).find { |word| word.match?(SCRIPT) } or return nil
        unless script.start_with?("/")
          cwd = @cwd_of.call(pid.to_i) or return nil
          script = File.expand_path(script, cwd)
        end
        File.expand_path("../..", script)
      end

      # Does a writer running from +checkout+ write this library? Yes when
      # its checkout cannot be told, is this one, or holds a db/ that
      # resolves to this library's (a link into it).
      def this_library?(checkout)
        return true if checkout.nil? || same_place?(checkout, File.dirname(@db_dir))

        theirs = File.join(checkout, "db")
        File.exist?(theirs) && same_place?(theirs, @db_dir)
      end

      def same_place?(one, other)
        File.realpath(one) == File.realpath(other)
      rescue SystemCallError
        File.expand_path(one) == File.expand_path(other)
      end

      def other_checkout_writer(detail, checkout)
        Writer.new(kind: "writer process in another checkout", run_class: :catalog_writer, blocking: false,
                   detail: "#{detail} — runs from #{checkout}, whose library is not this one, so it does not block")
      end

      # -- rendering --------------------------------------------------------------

      # The announcement, one string per line. +stages+: true prints every
      # stage's row (the dry run and the run log); false prints the
      # heaviest few.
      def self.render(report, stages: true, heaviest: 8)
        Render.new(report).lines(stages: stages, heaviest: heaviest)
      end

      # The announcement's text.
      class Render
        def initialize(report)
          @report = report
        end

        def lines(stages:, heaviest:)
          out = ["rebuild preflight — read before anything is dropped"]
          out.concat(price_lines(stages: stages, heaviest: heaviest))
          out.concat(disk_lines)
          out.concat(writer_lines)
          out << verdict
        end

        private

        def fmt(seconds) = Eta.format_seconds(seconds)
        def human(bytes) = RebuildPreflight.human(bytes)

        def price_lines(stages:, heaviest:)
          forecast = @report.forecast
          loads = forecast.stages.count { |stage| !stage.corpus }
          head = "  price: ~#{fmt(forecast.total)} summed over #{forecast.priced.size} of " \
                 "#{forecast.stages.size} stages (#{loads} source loads + #{forecast.stages.size - loads} " \
                 "corpus stages; each stage's latest ledger row)"
          notes = []
          notes << "#{forecast.estimated.size} priced from a sync row (an estimate)" if forecast.estimated.any?
          if forecast.from_full_sync.any?
            notes << "#{forecast.from_full_sync.size} priced from a later full sync load (it loaded at least what " \
                     "the last rebuild did)"
          end
          if forecast.from_standalone.any?
            notes << "#{forecast.from_standalone.size} priced from a lemma-enrich --index-only run (an estimate)"
          end
          notes << "#{forecast.unpriced.size} UNPRICED (no ledger row: first run, no estimate)" if
            forecast.unpriced.any?
          head += " — #{notes.join(', ')}" if notes.any?
          out = [head]
          out << last_full_line(forecast.last_full)
          dated = forecast.priced.filter_map(&:finished_at)
          out << "    basis rows dated #{day(dated.min)} … #{day(dated.max)}" if dated.any?
          shown = stages ? forecast.stages : forecast.priced.max_by(heaviest, &:seconds)
          out << (stages ? "    every stage, in run order:" : "    heaviest #{shown.size}:")
          shown.each { |stage| out << stage_line(stage) }
          out
        end

        def stage_line(stage)
          return format("      %-34<l>s %<t>s", l: stage.label, t: noted_price(stage)) if stage.note

          price = if stage.estimated? then "~#{fmt(stage.seconds)} (sync row)"
                  elsif stage.full_sync? then "~#{fmt(stage.seconds)} (full sync load #{day(stage.finished_at)})"
                  elsif stage.standalone?
                    "~#{fmt(stage.seconds)} (lemma-enrich --index-only #{day(stage.finished_at)})"
                  elsif stage.priced? then "~#{fmt(stage.seconds)}"
                  else "unpriced"
                  end
          format("      %-34<l>s %<t>s", l: stage.label, t: price)
        end

        def noted_price(stage)
          return stage.note if stage.note.include?("costs nothing") || !stage.priced?

          "~#{fmt(stage.seconds)} (#{stage.note})"
        end

        def last_full_line(last)
          return "    last completed full rebuild: none recorded" if last.nil?

          "    last completed full rebuild: #{fmt(last.seconds)} wall (started #{day(last.started_at)})"
        end

        def day(time) = time.respond_to?(:utc) ? time.utc.strftime("%Y-%m-%d") : time.to_s[0, 10]

        def disk_lines
          disk = @report.disk
          out = if disk.fresh
                  ["  disk: no database here — nothing to drop; the build is estimated at " \
                   "≈ #{human(disk.fresh.bytes)} (#{disk.fresh.basis})"]
                else
                  ["  disk: drop-first — the run deletes #{human(disk.drop_bytes)} " \
                   "(#{disk.files.size} file(s): catalog + fulltext family with sidecars), then builds fresh ones"]
                end
          if disk.free_bytes.nil?
            out << "    free space unreadable (df) — the need is ≈ #{human(disk.need)}; check by hand"
            return out
          end
          if disk.fresh
            out << "    need ≈ #{human(disk.need)} (#{DISK_HEADROOM}× the estimate — a declared margin); " \
                   "available #{human(disk.available)}"
          else
            out << "    need ≈ #{human(disk.need)} (#{DISK_HEADROOM}× what it replaces — a declared margin); " \
                   "available at the drop #{human(disk.available)} (free now #{human(disk.free_bytes)} + freed by " \
                   "the drop #{human(disk.drop_bytes - disk.pinned_bytes)})"
          end
          disk.pinned.each do |pid, command, path|
            out << "    ⚠ pid #{pid} (#{command}) holds #{File.basename(path)} open — its " \
                   "#{human(disk.files.to_h.fetch(path, 0))} stay pinned after the drop until it lets go"
          end
          if disk.tight?
            out << "    ⚠ inside the margin: the build fits only if it does not outgrow " \
                   "#{disk.fresh ? 'the estimate' : 'what it replaces'}"
          end
          out
        end

        def writer_lines
          return ["  writers: none (catalog write window free · no fetch lock held · no writer process)"] if
            @report.writers.empty?

          ["  writers: #{@report.writers.size} found"] +
            @report.writers.map { |writer| "    #{writer.blocking ? '⚠' : '·'} #{writer.kind}: #{writer.detail}" }
        end

        def verdict
          blockers = @report.blockers
          return "  verdict: CLEAR — nothing blocks the rebuild" if blockers.empty?

          "  verdict: BLOCKED — #{blockers.join('; ')}"
        end
      end
    end
  end
end
