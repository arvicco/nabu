# frozen_string_literal: true

require "sequel"
require_relative "store/fold_version"

module Nabu
  # Persistence boundary for the derived catalog (architecture §5). Owns the
  # DB connection, the migration runner, and the Sequel model classes.
  #
  # Model/DB binding: Sequel model classes bind to a database at
  # class-definition time, but the suite needs a fresh migrated in-memory DB
  # per store test while production uses a file DB. The standard Sequel
  # solution is used here: models are defined against Sequel::Model.db and
  # rebound with #set_dataset. Store.setup!(db) sets Sequel::Model.db, loads
  # the model files once, and on every (idempotent) call rebinds each model's
  # dataset to the given handle — so any db handle works and tests can swap in
  # a fresh in-memory database between runs.
  #
  # == Lock tolerance (P17-7): journal_mode=WAL + explicit busy_timeout
  #
  # Owner defect 2026-07-13: `nabu rebuild` died mid-papyri with
  # SQLite3::BusyException — a concurrent READER (an agent's `sqlite3
  # -readonly` session) held a SHARED lock while the loader committed. In
  # rollback-journal mode (SQLite's default) a COMMIT needs the EXCLUSIVE
  # lock, so ONE leisurely reader kills the writer once the busy wait runs
  # out — and no timeout fixes an unbounded reader.
  #
  # THE WAL VERDICT: WAL wins, timeout alone loses. journal_mode=WAL lets N
  # readers and 1 writer run concurrently — readers get a stable snapshot,
  # the writer appends to the -wal and never waits for them. That is exactly
  # this corpus's usage pattern: MCP/agent/CLI reads during owner syncs,
  # rebuilds, and batch producers. Costs, weighed honestly:
  # - `-wal`/`-shm` sidecar files appear next to each db while connections
  #   are open (the last connection checkpoints and removes the -wal on
  #   close). `nabu backup` copies live sidecars with each db and prunes
  #   stale ones at the target (Nabu::Backup, ops.md §9) — a main file
  #   restored next to an outdated -wal would replay old frames over it.
  # - Readonly opens of a WAL db work (sqlite ≥ 3.22 read-only WAL; db/ is
  #   local and writable, so the -shm poses no problem), and `sqlite3
  #   -readonly` sessions no longer endanger a writer — that is the point.
  # - WAL does not work across network filesystems; db/ is local APFS.
  # - PRAGMA journal_mode=WAL PERSISTS in the file. It is set here on every
  #   read-write connect — idempotent and self-healing, so existing dbs flip
  #   on their first open by this code and no migration is needed. Readonly
  #   connects never set it (the pragma would attempt a write); they inherit
  #   whatever the file already says.
  #
  # BUSY_TIMEOUT_MS still matters under WAL: it covers writer-vs-writer
  # overlap (a batch producer committing while a sync runs) and readers of a
  # db still in rollback mode (first readonly open before any writer flipped
  # it). Value: the longest LEGITIMATE lock holder is seconds-scale — MCP
  # reads are ms, batch links readbacks and loader/indexer commits are
  # single-digit seconds — so 10 s is that worst case with a comfortable
  # margin, while a genuinely wedged lock still fails inside a human's
  # patience. (Sequel's sqlite default is 5 s — the crash showed "implicit
  # and shorter than the longest reader" is not a policy; this is.) One
  # caveat, deliberately accepted: sqlite3's C-level busy handler blocks the
  # GVL, so two writer THREADS in one process would burn the timeout instead
  # of handing over — nabu's concurrent writers are separate processes
  # (owner CLI, agents, MCP server), where the wait works (tested).
  module Store
    MIGRATIONS_DIR = File.expand_path("../../db/migrate", __dir__)

    # Model constant => backing CATALOG table. Order matters only for
    # readability. Runs, pins, and revisions are LEDGER models — see
    # Store::Ledger (P7-1): they live in db/history.sqlite3, which rebuild
    # never drops, and are bound by Ledger.setup!.
    MODELS = {
      Source: :sources,
      Document: :documents,
      Passage: :passages,
      Provenance: :provenance,
      Enrichment: :enrichments,
      Dictionary: :dictionaries,
      DictionaryEntry: :dictionary_entries,
      DictionaryCitation: :dictionary_citations,
      DictionaryReflex: :dictionary_reflexes,
      DictionaryCrossref: :dictionary_crossrefs,
      DocumentTimeline: :document_axes,
      LanguageName: :language_names,
      LanguageRecord: :language_records,
      UrnNote: :urn_notes,
      SourceRecord: :source_records
    }.freeze

    # How long any connection waits on a locked database before raising
    # (SQLite busy_timeout; Sequel's sqlite adapter takes :timeout in ms).
    # See the class doc: longest legitimate lock holder (seconds) + margin.
    BUSY_TIMEOUT_MS = 10_000

    # == Rebuild-mode pragmas (P36-2) — NEVER on the live sync path
    #
    # `nabu rebuild` drops the derived catalog and regenerates it from
    # canonical/ alone (architecture §1); the db it is writing is therefore
    # DISPOSABLE for the length of the run. That licenses a fast-and-unsafe
    # connection profile the live sync path must never use:
    #
    # - synchronous=OFF: skip the per-commit fsync. A power loss or OS crash
    #   mid-rebuild can leave the derived catalog corrupt — which is FINE and
    #   the whole point of derived data: db/ is a pure function of canonical/,
    #   so a crashed rebuild is simply RE-RUN (rm + rebuild), never recovered.
    #   On the LIVE sync path a crash must not corrupt the catalog (it holds
    #   the derived mirror read live by MCP/CLI), so this stays rebuild-only.
    # - WAL STAYS ON (write_ahead_log! still runs first): it keeps concurrent
    #   readers safe from the P17-7 BusyException and never blocks the writer.
    #   synchronous=OFF is the durability knob under WAL; the corruption window
    #   is power-loss / OS-crash, NOT a clean process abort.
    # - a large page cache + in-memory temp store: fewer cache spills during
    #   the bulk insert and secondary-index (re)builds, which land in memory
    #   rather than a temp file.
    #
    # Negative cache_size is KiB of page cache; -262_144 → 256 MiB.
    REBUILD_CACHE_KIB = -262_144

    # == Live-connection profile (P112-3 — the storage review R6)
    #
    # Measured 2026-10-01: live connections ran SQLite's defaults — a 2 MB
    # page cache and no mmap — against a 124 GB catalog and a ~40 GB
    # index. The live profile raises the per-connection page cache to
    # 64 MiB and memory-maps up to 8 GiB of the file (reads come straight
    # off the page cache via the mapping instead of read() copies; the OS
    # evicts under pressure, so the number is a CEILING on address-space
    # use, not an allocation). Applied to read-write AND read-only
    # connects — both pragmas are per-connection and read-path knobs.
    # The request is a ceiling twice over: the engine clamps it to its
    # compile-time SQLITE_MAX_MMAP_SIZE (measured 2 GiB-epsilon, 0x7fff0000,
    # on this build — unchanged from 3.53.2 to 3.54.1; the pragma reports
    # what it actually granted).
    LIVE_CACHE_KIB = -65_536
    LIVE_MMAP_BYTES = 8 * (1024**3)

    # == The index-writer profile (connect_fulltext writer_profile: :index)
    #
    # The connections that WRITE the fulltext index at sync/index-refresh
    # time walk the fts5 segment B-trees and the ~62M-row lemma table's
    # three secondary indexes on every batch — a 64 MiB cache churns
    # against a ~60 GB file, and every miss is a page read the batch
    # waits on. 512 MiB is one writer connection at a time (the write
    # lock admits one), so the cost is bounded and per-process; readers
    # and casual connects keep the live profile. Same negative-KiB
    # convention as the others.
    INDEX_WRITER_CACHE_KIB = -524_288

    # == page_size: a one-way door per file generation
    #
    # PRAGMA page_size only takes effect on a FRESH file (before its first
    # write and before WAL mode engages); on an existing database it is a
    # documented no-op. Every read-write connect issues it anyway, so each
    # file adopts its page size at its next from-scratch creation and keeps
    # whatever it was born with until then (pinned on scratch files in
    # test/store/connection_profile_test.rb, both halves).
    #
    # PAGE_SIZE (8192, P112-3) is every file's size — the ledger, the
    # journals, the vectors store, the fulltext index and its lanes. The
    # first files were created at SQLite's 4096 default; 8192 halves the
    # page count on the big B-trees (shallower interior paths, fewer page
    # headers, better sequential IO on the big scans).
    #
    # CATALOG_PAGE_SIZE (32768) is the catalog file's alone, applied only
    # through Store.connect_catalog — the from-scratch creators (the full
    # rebuild's fresh_db and the CLI's first-sync open_or_create_catalog).
    # Measured 2026-11-23 on a 500k-row sample of real passages loaded in
    # id order: file size -9.1% against 8192 (table-leaf unused space
    # 14.0% -> 5.0% — long passage records stop stranding the tail of
    # every small page), urn-lookup speed unchanged, WAL bytes for
    # scattered single-row updates x3.2 (each touched page is logged
    # whole). The WAL cost is acceptable because catalog writes are bulk
    # loads; 65536 bought only 2 more points for 1.6x more WAL, 16384 only
    # -5.4%. Memory is unchanged: every cache_size here is negative KiB
    # (a byte budget, not a page count) and LIVE_MMAP_BYTES is bytes.
    # Snapshots keep the source's size (VACUUM INTO copies it, tested).
    PAGE_SIZE = 8192
    CATALOG_PAGE_SIZE = 32_768

    # == Post-load ANALYZE (P42-4) — query-planner hygiene (ops §10)
    #
    # The live catalog had NEVER been ANALYZEd (measured 2026-07-20): SQLite's
    # planner was choosing index/scan strategies off its hard-coded default
    # row estimates, not the real distribution of a 62.8M-passage corpus.
    # ANALYZE rewrites sqlite_stat1; +analysis_limit+ caps how many rows per
    # index the pass samples so it stays BOUNDED on a huge table — the full
    # pass is unbounded, the bounded pass measured 148s at 62.8M passages
    # (2026-07) and ~335 s on the live library by 2026-12 — why a sync's
    # pass keeps a freshness window (SyncRunner::ANALYZE_FRESH_SECONDS).
    # 1000 is SQLite's own recommended bounded-analyze value: a fixed engine
    # tuning knob (larger only buys marginally better estimates for more time),
    # NOT a corpus measurement, so no growth wave can make it stale.
    # const: SQLite-recommended bounded-ANALYZE sample cap (engine knob, growth-invariant)
    ANALYSIS_LIMIT = 1000

    # What a post-load ANALYZE did, for the one honest report line (P42-4).
    # +seconds+ is the elapsed wall time; +scope+ names what was refreshed
    # ("catalog" or "catalog + index"). A nil AnalyzeReport on a sync Outcome
    # or rebuild Result means ANALYZE was SKIPPED (a non-bulk load, or a
    # rebuild that re-derived nothing) — the reporting line stays silent.
    AnalyzeReport = Data.define(:seconds, :scope)

    module_function

    # Open a Sequel database for +url+ (e.g. "sqlite::memory:" or a file path).
    # SQLite enforces foreign keys per connection, so the pragma rides the
    # per-connection hook (with_live_pragmas foreign_keys:) and every
    # pooled connection enforces them — not only the first, and whatever
    # the driver's own default.
    # +readonly+ opens the file with SQLITE_OPEN_READONLY (P8-1: the MCP
    # surface must be POSITIVELY unable to write — the engine refuses, not
    # just our code declining to). Readonly connects carry the busy timeout
    # too: a reader waiting on a rollback-mode writer's commit is just as
    # real as the reverse. +rebuild+ (P36-2) layers the fast-and-unsafe
    # rebuild-mode pragmas ON TOP of WAL — for `nabu rebuild` ONLY.
    # +after_connect+ (a callable on each raw connection) is Sequel's
    # per-connection hook — the links union (Store::LinkLayers) installs
    # its ATTACH and temp views with it. +page_size+ is the fresh-file page
    # size (class doc); only Store.connect_catalog passes a non-default one.
    def connect(url, readonly: false, rebuild: false, after_connect: nil, page_size: PAGE_SIZE)
      opts = { readonly: readonly, timeout: BUSY_TIMEOUT_MS,
               after_connect: with_live_pragmas(after_connect, foreign_keys: true) }
      db = Sequel.connect(sqlite_url(url), **opts)
      if (db.database_type == :sqlite) && !readonly
        db.run("PRAGMA page_size = #{Integer(page_size)}") # fresh files only (class doc)
        FoldVersion.stamp_fresh!(db) # after page_size (the stamp writes page 1): a new file records its fold
        write_ahead_log!(db)
        rebuild_pragmas!(db) if rebuild
      end
      FoldVersion.adopt_library!(db) # a library catalog folds this process as it was built
    end

    # The catalog file's own connect: Store.connect with the catalog page
    # size (CATALOG_PAGE_SIZE, class doc). Used by the from-scratch
    # creators; on an existing catalog it is exactly Store.connect.
    def connect_catalog(url, **)
      connect(url, page_size: CATALOG_PAGE_SIZE, **)
    end

    # The live-connection profile (class doc above): read-path knobs, safe
    # and worthwhile on every connect — the rebuild profile's larger cache
    # (applied after, on the first connection) simply overrides the cache
    # half. Set on EVERY connection of the pool (Sequel's after_connect),
    # not only the first: a second thread's query opens its own. +hook+ is
    # the caller's own after_connect, run after. +foreign_keys+ turns on
    # foreign-key enforcement on each connection (Store.connect; the
    # full-text index declares no foreign keys and passes none).
    def with_live_pragmas(hook = nil, foreign_keys: false)
      lambda do |conn|
        if conn.is_a?(SQLite3::Database)
          conn.execute("PRAGMA foreign_keys = ON") if foreign_keys
          conn.execute("PRAGMA cache_size = #{LIVE_CACHE_KIB}")
          conn.execute("PRAGMA mmap_size = #{LIVE_MMAP_BYTES}")
        end
        hook&.call(conn)
      end
    end

    # How long the write-availability PROBE waits (P62 rider) — deliberately
    # a fraction of BUSY_TIMEOUT_MS: the probe exists to answer "is another
    # process mid-write?" in a quarter second, not to queue behind it.
    PROBE_TIMEOUT_MS = 250

    # The write-lock pre-flight (P62 rider — the owner's sync-vs-apply
    # collision): BEGIN IMMEDIATE on a throwaway short-timeout connection,
    # released at once. A concurrent writer (another sync, a rebuild, an
    # apply chain) raises Nabu::CatalogBusyError — one clean sentence the
    # CLI's Nabu::Error rescue turns into exit 1, BEFORE any work happens.
    # An absent file passes silently (open_or_create owns absence); nil on
    # success. This narrows the window, it cannot close it — a writer can
    # still arrive mid-run, which is why write commands ALSO rescue the
    # busy shape into the same clean message.
    #
    # == Cooperative peers queue (the late-launch collision, 2026-11-13)
    #
    # A busy catalog is not always a reason to fail: a parallel sync mid-load
    # holds its write transaction INSIDE the catalog write window
    # (Nabu::CatalogWriteLock), and a write command launched behind it would
    # queue fine on that window — but the pre-flight used to fire first and
    # kill it at startup. So a busy probe now takes the window (queueing,
    # with the window's own "catalog write window: <waiter> waiting on ..."
    # announcement, behind any cooperative holder) and RE-PROBES while
    # holding it. With the window held no cooperative peer can be writing,
    # so a still-busy catalog means a non-cooperating holder (a rebuild, a
    # lect apply chain, a stray process) and CatalogBusyError fires as
    # before — immediately when the window was free. The window is released
    # as soon as the re-probe answers: the pre-flight only waits its turn,
    # the command's own writes take the window again where they need it.
    # +waiter+ names the command in the waiting line; +announce+ is the
    # window's announce seam (stderr by default).
    #
    # == The bounded wait (unattended chains, 2026-12-13)
    #
    # A chain of queued commands behind a long writer used to fail link by
    # link at this pre-flight. +wait+ (seconds; 0 = fail at once, the
    # default here — the CLI resolves it with #lock_wait_seconds) lets a
    # busy re-probe poll instead, every +poll+ seconds, OUTSIDE the window
    # (so cooperative peers are never blocked by a waiter), with one line
    # when the wait starts — naming the catalog's other holders through the
    # +holders+ probe ([[pid, command, path]], lsof by default) — and one
    # when it ends. A wait that runs out raises CatalogBusyError saying so.
    def assert_writable!(path, waiter: "pre-flight", announce: nil, wait: 0, poll: LOCK_WAIT_POLL_S,
                         holders: nil, clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) })
      return nil unless File.file?(path.to_s)
      return nil unless write_probe_busy?(path)

      say = announce || ->(line) { warn(line) }
      started = nil
      loop do
        busy = CatalogWriteLock.hold(db_dir: File.dirname(path.to_s), slug: waiter, announce: announce) do
          write_probe_busy?(path)
        end
        break unless busy
        raise Nabu::CatalogBusyError, path unless wait.positive?

        if started.nil?
          started = clock.call
          probe = holders || lambda do |paths|
            require_relative "ops/rebuild_preflight"
            Ops::RebuildPreflight.lsof_holders(paths)
          end
          say.call("waiting for the catalog lock held by #{lock_holder_phrase(probe.call([path.to_s]))} " \
                   "— up to #{wait_words(wait)}")
        end
        raise Nabu::CatalogBusyError.new(path, waited: wait_words(wait)) if clock.call - started >= wait

        sleep [poll, wait].min
      end
      say.call("catalog lock free after #{(clock.call - started).round}s — continuing") if started
      nil
    end

    # Seconds between re-probes of a bounded wait — the probe itself is a
    # quarter second, so this costs nothing while a writer runs.
    # const: poll cadence, not a corpus claim
    LOCK_WAIT_POLL_S = 5
    # The unattended default bound (minutes) and the env that changes it.
    # const: an operator bound, not a corpus claim
    LOCK_WAIT_DEFAULT_MIN = 15
    LOCK_WAIT_ENV = "NABU_CATALOG_LOCK_WAIT"

    # The wait bound in seconds for a write command's pre-flight: an
    # explicit +flag+ (minutes) wins; an +attended+ run (a person at a
    # terminal, who re-runs) otherwise fails fast; an unattended one waits
    # LOCK_WAIT_ENV minutes, else LOCK_WAIT_DEFAULT_MIN. 0 = fail at once.
    def lock_wait_seconds(flag:, env: ENV, attended: IndexPreflight.attended?)
      minutes = if flag then flag
                elsif attended then 0
                else env.fetch(LOCK_WAIT_ENV, nil).to_s.strip.then { |v| v.empty? ? LOCK_WAIT_DEFAULT_MIN : v }
                end
      value = Float(minutes, exception: false)
      if value.nil? || value.negative?
        raise Nabu::ValidationError, "catalog lock wait: #{minutes.inspect} is not a number of minutes " \
                                     "(#{LOCK_WAIT_ENV} / --lock-wait; 0 = fail at once)"
      end
      (value * 60).round
    end

    # "pid N (command)", "one of pid N (c), pid M (d)", or "another
    # process" — the catalog's other open handles (this process excluded).
    # lsof cannot tell the writer from readers, so several are named.
    def lock_holder_phrase(rows)
      others = rows.reject { |pid, _, _| pid == Process.pid }.uniq { |pid, _, _| pid }
      named = others.map { |pid, command, _| command ? "pid #{pid} (#{command})" : "pid #{pid}" }
      return "another process" if named.empty?

      named.size == 1 ? named.first : "one of #{named.join(', ')}"
    end

    def wait_words(seconds)
      return "#{(seconds / 60).round} min" if seconds >= 60 && (seconds % 60).zero?

      "#{format('%g', seconds)}s"
    end

    # One BEGIN IMMEDIATE on a throwaway short-timeout connection, released
    # at once: true when another connection holds the write lock.
    def write_probe_busy?(path)
      db = Sequel.connect(sqlite_url(path), timeout: PROBE_TIMEOUT_MS)
      begin
        db.run("BEGIN IMMEDIATE")
        db.run("ROLLBACK")
        false
      rescue Sequel::DatabaseError => e
        return true if busy_error?(e)

        raise
      ensure
        db.disconnect
      end
    end

    # The SQLite busy shape, wherever Sequel wrapped it.
    def busy_error?(error)
      error.message.match?(/database is locked|BusyException/i)
    end

    # Delete a SQLite database file TOGETHER WITH its WAL sidecars. Deleting
    # only the main file while a long-running process still holds the old
    # inode leaves its `-shm` behind at the path; the next connection then
    # dies with "disk I/O error" on PRAGMA journal_mode=wal (the 2026-08-02
    # rebuild incident — a nine-day `nabu mcp` held the shm across the drop).
    # Any drop-and-recreate of a WAL database goes through here.
    def drop_database_files!(path)
      [path, "#{path}-wal", "#{path}-shm"].each { |file| FileUtils.rm_f(file) }
    end

    # The fulltext family's drop: the main index file AND its lane files
    # (Store::Lanes), each with its sidecars. A full rebuild regenerates the
    # catalog, so every passage id a lane row names is about to be re-minted
    # — a surviving lane would answer with the wrong passages.
    def drop_fulltext_files!(path)
      [path, *Lanes.paths_for(path)].each { |file| drop_database_files!(file) }
    end

    # Open the fulltext index database (architecture §2: a SEPARATE SQLite file
    # from the catalog). Same scheme-less-path handling as #connect so callers
    # can pass config.fulltext_path directly. No foreign_keys pragma: the index
    # is a standalone FTS5 table with no relational integrity to enforce (its
    # only link to the catalog is the UNINDEXED passage_id column). +rebuild+
    # (P36-2) applies the same rebuild-mode profile — the fulltext db is
    # derived-of-derived, so it is even more disposable.
    #
    # Every read-write fulltext connect PINS synchronous=NORMAL under WAL:
    # a commit no longer fsyncs, only checkpoints do, so a power loss can
    # roll back the last few commits but never corrupts the file. Sound
    # for the index because it is derived-of-derived and re-runnable (the
    # slice-pending marker heals a lost tail); the cost it removes is
    # macOS F_FULLFSYNC per autocommit batch, paid thousands of times by
    # the bulk recipe's short autocommitted statements. Measured
    # 2026-11-11 on 3.53.2 and re-measured 2026-11-12 on the engine the
    # sqlite3 gem now bundles (2.10.2 → SQLite 3.54.1, compile options
    # identical but for MAX_SCHEMA): the build carries
    # DEFAULT_WAL_SYNCHRONOUS=1, so a WAL connection ALREADY defaults to
    # NORMAL — the pragma makes the fulltext's posture explicit and
    # build-independent rather than changing today's behavior. The
    # catalog connect deliberately sets nothing: its durability posture
    # (engine default — FULL outside WAL, the build's WAL default inside)
    # is an owner decision, not a rider on an index change.
    # +writer_profile: :index+ layers the INDEX_WRITER_CACHE_KIB cache on
    # top of the live profile for the sync/index-refresh writer only.
    # Every connection ATTACHes the lane files that exist beside the main
    # file (Store::Lanes — the cjk and trigram lanes' own files), with the
    # same riders applied per attached schema.
    def connect_fulltext(url, readonly: false, rebuild: false, writer_profile: nil)
      main_file = Lanes.main_file(url)
      attach = ->(conn) { Lanes.attach_existing!(conn, main_file, readonly: readonly, rebuild: rebuild) }
      db = Sequel.connect(sqlite_url(url), readonly: readonly, timeout: BUSY_TIMEOUT_MS,
                                           after_connect: with_live_pragmas(attach))
      if (db.database_type == :sqlite) && !readonly
        db.run("PRAGMA page_size = #{PAGE_SIZE}") # fresh files only (class doc)
        FoldVersion.stamp_fresh!(db) # after page_size (the stamp writes page 1): a new index records its fold
        write_ahead_log!(db)
        db.run("PRAGMA synchronous = NORMAL")
        rebuild_pragmas!(db) if rebuild
        index_writer_pragmas!(db) if writer_profile == :index
        # A killed writer's journaled engine-config restore (the intent
        # journal — Store::EngineIntents): replayed here, on the next
        # read-write connect, for every journaled writer that is gone.
        EngineIntents.replay!(db)
      end
      FoldVersion.adopt_library!(db) # a library index folds this process as it was built
    end

    # The index-writer profile (INDEX_WRITER_CACHE_KIB note) — applied
    # last, so it wins over both the live and the rebuild cache.
    def index_writer_pragmas!(db)
      db.run("PRAGMA cache_size = #{INDEX_WRITER_CACHE_KIB}")
      db
    end

    # Apply the rebuild-mode pragmas (class doc above) to a connected read-write
    # SQLite handle; no-op for a non-sqlite handle. REBUILD ONLY — synchronous=OFF
    # trades crash-durability for speed and is only sound because the whole db
    # is regenerable from canonical/. Returns +db+.
    def rebuild_pragmas!(db)
      return db unless db.database_type == :sqlite

      db.run("PRAGMA synchronous = OFF")
      db.run("PRAGMA cache_size = #{REBUILD_CACHE_KIB}")
      db.run("PRAGMA temp_store = MEMORY")
      db
    end

    # Flip +db+ to journal_mode=WAL (P17-7, class doc above): persistent in
    # the file, idempotent on every read-write connect, self-healing for dbs
    # created before WAL landed. The pragma RETURNS the resulting mode (a
    # row, so it goes through a dataset, not #run); ":memory:" databases
    # answer "memory" and are unaffected — they are per-connection and can
    # never contend anyway.
    def write_ahead_log!(db)
      db.fetch("PRAGMA journal_mode = wal").single_value
    end

    # Seal the SQLite file at +path+ for read-only SHIPPING (the demo slice,
    # Nabu::DemoBuild): fold the WAL into the main file and switch the
    # persistent journal mode back to rollback (DELETE), so the file opens
    # read-only with no -wal/-shm sidecars — on a read-only image layer a
    # WAL-mode file cannot even be opened without a writable -shm. Uses a
    # raw connect (Store.connect would flip WAL straight back on). The next
    # read-write Store.connect re-arms WAL as usual. Returns the new mode.
    def seal_rollback_journal!(path)
      db = Sequel.connect(sqlite_url(path), timeout: BUSY_TIMEOUT_MS)
      db.run("PRAGMA wal_checkpoint(TRUNCATE)")
      db.fetch("PRAGMA journal_mode = delete").single_value
    ensure
      db&.disconnect
    end

    # Write a transactionally consistent copy of the SQLite file at
    # +source+ to +target+ with VACUUM INTO, through a READ-ONLY connect:
    # the snapshot is one read transaction, so it sees committed pages
    # only — whatever sits in the -wal included, nothing half-written —
    # while live writers keep appending (the WAL verdict, class doc). A
    # plain file copy of a WAL db is the documented trap: the main file
    # alone lacks the frames still in the -wal, and a main file beside an
    # outdated -wal replays old frames over it. +target+ must not exist
    # (SQLite refuses a non-empty output file). The copy comes out in
    # rollback-journal mode; the first read-write Store.connect re-arms WAL.
    def vacuum_into!(source, target)
      db = Sequel.connect(sqlite_url(source), readonly: true, timeout: BUSY_TIMEOUT_MS)
      db.run("VACUUM INTO #{db.literal(target)}")
    ensure
      db&.disconnect
    end

    # Refresh +db+'s query-planner statistics with a BOUNDED ANALYZE (class
    # doc / ops §10, P42-4): PRAGMA analysis_limit caps per-index sampling so
    # the pass stays bounded on a huge table, then ANALYZE rewrites
    # sqlite_stat1. Returns the elapsed wall time in seconds (Float). Safe on
    # any connection — an in-memory or freshly-migrated db writes an
    # sqlite_stat1 for whatever indexes it has (legal, tested). No-op for a
    # non-sqlite handle (returns 0.0).
    def analyze!(db)
      return 0.0 unless db.database_type == :sqlite

      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      db.run("PRAGMA analysis_limit = #{ANALYSIS_LIMIT}")
      db.run("ANALYZE")
      Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
    end

    # A bare filesystem path (no "scheme:" prefix) is taken as a SQLite file so
    # callers can hand us config.catalog_path directly; real connection strings
    # ("sqlite::memory:", "postgres://…") pass through untouched.
    # A Windows drive path ("D:/a/x.sqlite3") starts like a one-letter URL
    # scheme; it is a file. It goes in the opaque form ("sqlite:D:/a/…"),
    # which the SQLite adapter reads whole as the database path — the
    # "sqlite://" form would take the drive letter for a host.
    def sqlite_url(url)
      return "sqlite:#{url.tr('\\', '/')}" if url.match?(%r{\A[a-z]:[\\/]}i)

      url.match?(/\A[a-z][a-z0-9+.-]*:/i) ? url : "sqlite://#{url}"
    end

    # == Deferred secondary indexes (P36-2)
    #
    # Non-unique secondary indexes on the bulk-load tables that `nabu rebuild`
    # DROPS after migrating the fresh schema and recreates once the replay is
    # done. Deferring turns ~N per-row B-tree maintenance ops during the bulk
    # insert into a single bulk CREATE INDEX at the end (SQLite builds an index
    # over an already-populated table in one sorted pass — cheaper than
    # incremental maintenance across millions of inserts).
    #
    # STRICTLY non-unique, query-only accelerators, enumerated explicitly
    # against the schema the migrations create (an applied migration is NEVER
    # edited — this drops/recreates the INDEX objects at rebuild time only):
    # passages' language (013) and provenance's passage_id (001) — the two
    # highest-insert-volume tables of a replay. (passages' single-column
    # document_id index left both the schema and this list at migration 048:
    # the unique (document_id, sequence) index's left prefix serves every
    # document_id probe.)
    # Dropping them can never change what a rebuild PRODUCES. Deliberately NOT
    # here: unique / constraint indexes (urn, (document_id, sequence)) which
    # enforce identity and back the loader's insert-time lookups,
    # documents.source_id which the per-source withdrawal sweep needs live,
    # and provenance.document_id, which backs the loader's per-attic-twin
    # "already journaled superseded?" probe: a re-pinned source atticks its
    # whole previous tree, and with that index dropped each twin was a full
    # scan of the millions of provenance rows the earlier sources had left
    # (the Hittite corpus's 25,000 twins: under a minute became an hour).
    # Document ids rise monotonically through a replay, so keeping it live
    # costs appends at the B-tree's right edge, not random maintenance.
    # Sequel derives the same default index name from the column spec that
    # create_table/add_index used, so drop-by-columns matches what was created.
    DEFERRED_REBUILD_INDEXES = [
      { table: :passages,   columns: :language },
      { table: :provenance, columns: :passage_id }
    ].freeze

    # Drop the deferred secondary indexes (class doc) so the bulk replay does no
    # incremental maintenance on them. REBUILD ONLY. Returns +db+.
    def drop_deferred_indexes!(db)
      DEFERRED_REBUILD_INDEXES.each { |ix| db.drop_index(ix[:table], ix[:columns]) }
      db
    end

    # Recreate the deferred secondary indexes over the now-populated tables,
    # after the replay and before the query-side rebuild stages that use them
    # (timeline/facets/indexer). Returns +db+.
    def create_deferred_indexes!(db)
      DEFERRED_REBUILD_INDEXES.each { |ix| db.add_index(ix[:table], ix[:columns]) }
      db
    end

    # Apply all pending migrations from db/migrate to +db+. Returns +db+.
    #
    # allow_missing_migration_files: phase-17 runs parallel packets on
    # reserved migration numbers (009 is another packet's; 010 landed
    # first, P17-3), so the sequence legitimately has a gap until the
    # phase merge closes it. The option only relaxes the contiguity
    # check — application order stays strictly numeric.
    def migrate!(db)
      require "sequel/extensions/migration"
      Sequel::Migrator.run(db, MIGRATIONS_DIR, allow_missing_migration_files: true)
      db
    end

    # Bind the store's models to +db+. Idempotent: first call loads the model
    # files (defining Nabu::Store::Source etc.), later calls just rebind their
    # datasets to +db+. Returns +db+.
    #
    # require_valid_table is switched off (globally, deliberately) BEFORE the
    # models load: `Sequel::Model(:dictionaries)` introspects its table at
    # class-definition time, and a LIVE catalog is only migrated on the write
    # paths (sync, rebuild) — the read surfaces (status/search/define, and
    # the MCP server, which opens READONLY and can never migrate) must open a
    # catalog that predates the newest migration without setup! itself
    # raising "no such table" (the P11-4 review blocker: migration 006 added
    # tables, and every CLI command crashed against a pre-006 catalog).
    # Global, not per-model, so the NEXT table-adding migration cannot
    # reintroduce the bug model by model; the cost — no definition-time
    # table-name validation — is covered by the suite's freshly-migrated
    # stores exercising every model. Runtime protection for genuinely absent
    # tables stays where it always was: the callers' table_exists? guards
    # (Query::Define, MCP nabu_define, CLI define).
    def setup!(db)
      Sequel::Model.require_valid_table = false
      Sequel::Model.db = db
      if @models_loaded
        MODELS.each_key { |const| const_get(const).set_dataset(db[MODELS.fetch(const)]) }
      else
        require_relative "store/source"
        require_relative "store/document"
        require_relative "store/passage"
        require_relative "store/provenance"
        require_relative "store/enrichment"
        require_relative "store/dictionary"
        require_relative "store/dictionary_entry"
        require_relative "store/dictionary_citation"
        require_relative "store/dictionary_reflex"
        require_relative "store/dictionary_crossref"
        require_relative "store/document_timeline"
        require_relative "store/language_name"
        require_relative "store/language_record"
        require_relative "store/urn_note"
        require_relative "store/source_record"
        @models_loaded = true
      end
      db
    end
  end
end

require_relative "store/lanes"
require_relative "store/engine_intents"
require_relative "store/stale_aggregates"
require_relative "store/index_cost_classes"
require_relative "store/ledger"
require_relative "store/stage_timings"
require_relative "store/inspected_text_scan"
require_relative "store/links_journal"
require_relative "store/links_journal_bulk"
require_relative "store/source_content_identity"
require_relative "store/lect_journal"
require_relative "store/lect_facets"
require_relative "store/artifact_scripts"
require_relative "store/source_stats"
require_relative "store/source_aggregates"
require_relative "store/place_index"
require_relative "store/person_index"
require_relative "store/fts_structure"
require_relative "store/lane_coverage"
require_relative "store/index_delta"
require_relative "store/loader"
require_relative "store/dictionary_loader"
require_relative "store/language_dossier_loader"
require_relative "store/note_loader"
require_relative "store/lemma_shelf_loader"
require_relative "store/silver_lemma_cache"
require_relative "store/source_dossier_loader"
require_relative "store/rebuild_runs"
require_relative "store/backup_runs"
require_relative "store/run_recorder"
require_relative "store/derivation_stamp"
require_relative "store/lemma_frequencies"
require_relative "store/cjk_bigrams"
require_relative "store/indexer"
require_relative "store/translation_index"
require_relative "store/gloss_index"
require_relative "store/annotation_index"
require_relative "store/gloss_line_index"
require_relative "store/meaning_index"
require_relative "store/silver_lemma_indexer"
require_relative "store/alignment_indexer"
require_relative "store/row_buffer"
require_relative "store/builder_write"
require_relative "store/timeline_builder"
require_relative "store/silver_dates"
require_relative "store/silver_meter"
require_relative "store/facet_builder"
require_relative "store/passage_facet_builder"
require_relative "store/entity_index"
require_relative "store/loan_index"
require_relative "store/entry_facet_builder"
require_relative "store/kind_builder"
require_relative "store/dictionary_stats"
require_relative "store/date_census"
require_relative "store/same_sentence_links"
require_relative "store/work_registry"
require_relative "store/lemma_rollup"
require_relative "store/century_words"
require_relative "store/passage_strata"
require_relative "store/century_term_words"
require_relative "store/hiero_postings_builder"
require_relative "store/sign_concordances"
require_relative "store/sign_search"
require_relative "store/han_keys"
require_relative "store/tier_runs"
require_relative "store/findspot_texts"
require_relative "store/source_words"
require_relative "store/reflex_roots_indexer"
require_relative "store/index_maintenance"
