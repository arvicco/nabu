# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "nabu/ops/rebuild_preflight"

# Nabu::Ops::RebuildPreflight — the full rebuild's BEFORE half: the per-stage
# price from the ledger's own rows, the drop-first disk arithmetic, and the
# writers that must refuse the run — all read before anything is dropped.
class RebuildPreflightTest < Minitest::Test
  P = Nabu::Ops::RebuildPreflight
  T0 = Time.utc(2026, 11, 20)

  def setup
    @dir = Dir.mktmpdir("nabu-rebuild-preflight")
    @db_dir = File.join(@dir, "db")
    @canonical = File.join(@dir, "canonical")
    FileUtils.mkdir_p([@db_dir, @canonical])
    @ledger = Nabu::Store::Ledger.open!(File.join(@dir, "history.sqlite3"))
    @holder_calls = []
  end

  def teardown
    @ledger.disconnect
    FileUtils.rm_rf(@dir)
  end

  def catalog = File.join(@db_dir, "catalog.sqlite3")
  def fulltext = File.join(@db_dir, "fulltext.sqlite3")

  def preflight(slugs: %w[pap cdli], free: 10_000_000, holders: [], ps_text: "", trickle_dir: nil,
                record_path: nil, cwds: {})
    P.new(db_dir: @db_dir, catalog_path: catalog, fulltext_path: fulltext, canonical_dir: @canonical,
          slugs: slugs, ledger: @ledger, trickle_dir: trickle_dir, free_bytes: ->(_dir) { free },
          record_path: record_path,
          holders: lambda { |paths|
            @holder_calls << paths
            holders
          },
          ps_output: -> { ps_text }, own_pids: [Process.pid],
          cwd_of: ->(pid) { cwds.fetch(pid.to_i, @dir) })
  end

  def record(scope, stage, seconds, at: T0)
    Nabu::Store::StageTimings.record!(@ledger, kind: "rebuild", scope: scope, stage: stage, seconds: seconds, at: at)
  end

  def write_bytes(path, bytes) = File.binwrite(path, "x" * bytes)

  # -- the price --------------------------------------------------------------

  def test_every_stage_is_priced_from_its_latest_rebuild_row_or_listed_unpriced
    record("pap", "load", 900)
    record("pap", "load", 600, at: T0 + 86_400) # the latest row governs
    record("corpus", "timeline", 120)
    record("corpus", "fts_lemma", 3_000)
    Nabu::Store::StageTimings.record!(@ledger, kind: "sync", scope: "cdli", stage: "load", seconds: 9_999)

    forecast = preflight.forecast

    corpus_count = Nabu::RebuildProfile::CORPUS_STAGE_LABELS.size
    assert_equal 2 + corpus_count, forecast.stages.size, "every load, then every profiled corpus stage"
    assert_equal ["load pap", "load cdli", "code identities"], forecast.stages.first(3).map(&:label)
    assert_includes forecast.stages.map(&:label), "timeline"
    assert_in_delta 3_720.0 + 9_999, forecast.total, 0.001, "600 + 120 + 3000, plus cdli's sync-row estimate"
    refute_includes forecast.unpriced.map(&:label), "load cdli"
    assert_equal([["load cdli", :sync]], forecast.estimated.map { |stage| [stage.label, stage.basis] })
    assert_equal 2 + corpus_count - 5, forecast.unpriced.size, "the backup with no target costs nothing"
  end

  # The verify stage says what it is priced from.
  def test_the_verify_stage_says_what_prices_it
    line = ->(report) { P.render(report).grep(/^\s+verify\s/).first }
    assert_match(/verify\s+unpriced: no rebuild has run it as a stage yet and `rake rebuild:verify` by hand/,
                 line.call(preflight.report))
    record("corpus", "verify", 2_700, at: T0)
    assert_match(/verify\s+~45m \(the last rebuild's verify stage, #{T0.strftime('%Y-%m-%d')}\)/,
                 line.call(preflight.report))
  end

  # The backup stage is said plainly: nothing to copy to costs nothing; a
  # box whose backup never ran makes a first copy, unpriced.
  def test_the_backup_stage_says_when_it_costs_nothing_and_when_it_is_a_first_copy
    line = ->(report) { P.render(report).grep(/^\s+backup\s/).first }
    assert_match(/backup\s+no backup target configured — one line, costs nothing/, line.call(preflight.report))

    target = "/Volumes/NabuBackup/nabu"
    unmounted = P.new(db_dir: @db_dir, catalog_path: catalog, fulltext_path: fulltext, canonical_dir: @canonical,
                      slugs: [], ledger: @ledger, free_bytes: ->(_dir) { 10_000_000 }, holders: ->(_paths) { [] },
                      ps_output: -> { "" }, backup_target: target, backup_mounted: ->(_target) { false })
    assert_match(/backup\s+the backup volume is not mounted — one line, costs nothing/, line.call(unmounted.report))

    mounted = P.new(db_dir: @db_dir, catalog_path: catalog, fulltext_path: fulltext, canonical_dir: @canonical,
                    slugs: [], ledger: @ledger, free_bytes: ->(_dir) { 10_000_000 }, holders: ->(_paths) { [] },
                    ps_output: -> { "" }, backup_target: target, backup_mounted: ->(_target) { true })
    assert_match(/backup\s+first copy, unpriced/, line.call(mounted.report))
    refute mounted.forecast.stages.find { |stage| stage.stage == "backup" }.priced?
  end

  # A source added since the last full rebuild has no rebuild row: its
  # heaviest sync load row is a first estimate (a fresh load is a full one,
  # so a later no-change sync's seconds would underprice it), labelled as
  # such. A rebuild row always wins over any sync row.
  def test_a_never_rebuilt_source_is_priced_from_its_heaviest_sync_load_row_and_labelled
    sync = lambda do |slug, seconds|
      Nabu::Store::StageTimings.record!(@ledger, kind: "sync", scope: slug, stage: "load", seconds: seconds)
    end
    sync.call("cdli", 240)
    sync.call("cdli", 3) # a later no-change sync: not the price of a fresh load
    sync.call("pap", 9_000)
    record("pap", "load", 60) # the rebuild row wins

    forecast = preflight.forecast
    pap, cdli = forecast.stages.first(2)

    assert_in_delta 60.0, pap.seconds, 0.001
    assert_equal :rebuild, pap.basis
    assert_in_delta 240.0, cdli.seconds, 0.001
    assert_equal :sync, cdli.basis
    lines = P.render(preflight.report)
    assert_match(/1 priced from a sync row \(an estimate\), \d+ UNPRICED/, lines[1])
    assert_includes lines, "      #{'load cdli'.ljust(34)} ~4m (sync row)"
    assert_includes lines, "      #{'load pap'.ljust(34)} ~1m"
  end

  # A sync that loaded at least the whole of what the last rebuild loaded
  # AFTER that rebuild is the source's latest FULL load, and it prices the
  # next rebuild's load — the 2026-12-21 rebuild priced wellcome at 12m25s
  # from its 2026-11-24 rebuild row (4,772 documents) though a sync had
  # since loaded 21,242 new documents (26,014 in all) in 1h06m; the load
  # took 1h11m. A sync that changed less (a no-change re-sync, a crawl's
  # small slice) is not a full load and never prices it.
  def sync_load(slug, seconds:, rows:, at:, added:, updated: 0)
    Nabu::Store::StageTimings.record!(@ledger, kind: "sync", scope: slug, stage: "load", seconds: seconds,
                                               rows: rows, at: at.getlocal)
    @ledger[:runs].insert(source_slug: slug, kind: "sync", started_at: (at - 60).getlocal,
                          finished_at: (at + 600).getlocal, added: added, updated: updated, status: "succeeded")
  end

  def test_a_later_full_sync_load_prices_the_source_over_an_older_rebuild_row
    Nabu::Store::StageTimings.record!(@ledger, kind: "rebuild", scope: "wellcome", stage: "load", seconds: 745,
                                               rows: 4_772, at: T0.getlocal)
    sync_load("wellcome", seconds: 3_966, rows: 26_014, at: T0 + (14 * 86_400), added: 21_242)
    sync_load("wellcome", seconds: 40, rows: 26_014, at: T0 + (15 * 86_400), added: 57) # a crawl slice

    stage = preflight(slugs: %w[wellcome]).forecast.stages.first
    assert_in_delta 3_966.0, stage.seconds, 0.001
    assert_equal :full_sync, stage.basis
    lines = P.render(preflight(slugs: %w[wellcome]).report)
    assert_match(/1 priced from a later full sync load/, lines[1])
    assert_includes lines, "      #{'load wellcome'.ljust(34)} ~1h06m (full sync load 2026-12-04)"
  end

  def test_a_partial_sync_or_one_before_the_rebuild_row_leaves_the_rebuild_price
    Nabu::Store::StageTimings.record!(@ledger, kind: "rebuild", scope: "tlhdig", stage: "load", seconds: 53,
                                               rows: 23_486, at: T0.getlocal)
    sync_load("tlhdig", seconds: 9_000, rows: 23_486, at: T0 - 86_400, added: 23_486) # before the rebuild row
    sync_load("tlhdig", seconds: 44, rows: 23_486, at: T0 + 86_400, added: 0, updated: 10) # a no-change re-sync

    stage = preflight(slugs: %w[tlhdig]).forecast.stages.first
    assert_in_delta 53.0, stage.seconds, 0.001
    assert_equal :rebuild, stage.basis

    sync_load("tlhdig", seconds: 91, rows: 25_287, at: T0 + (2 * 86_400), added: 1_806, updated: 23_481)
    stage = preflight(slugs: %w[tlhdig]).forecast.stages.first
    assert_in_delta 91.0, stage.seconds, 0.001, "a full re-parse after the rebuild row is the latest full load"
  end

  # The watcher's OVERRUN line and the log's stage line read the stage's
  # announced estimate: the preflight hands out the SAME figure it priced.
  def test_the_load_estimate_handed_to_the_run_is_the_preflight_price
    Nabu::Store::StageTimings.record!(@ledger, kind: "rebuild", scope: "wellcome", stage: "load", seconds: 745,
                                               rows: 4_772, at: T0.getlocal)
    sync_load("wellcome", seconds: 3_966, rows: 26_014, at: T0 + (14 * 86_400), added: 21_242)

    etas = preflight(slugs: %w[wellcome cdli]).forecast.load_etas
    assert_equal ["wellcome"], etas.keys, "an unpriced load hands out nothing (the run's own estimate stands)"
    assert_in_delta 3_966.0, etas["wellcome"].seconds, 0.001
    assert_equal 26_014, etas["wellcome"].basis_rows
    assert_predicate etas["wellcome"], :real?
  end

  def test_the_last_completed_full_run_is_the_wall_time_cross_check
    full = Nabu::Store::RebuildRuns.start!(@ledger, mode: "full", planned_stages: [], git_sha: "a", pid: 1, at: T0)
    Nabu::Store::RebuildRuns.complete!(@ledger, full, at: T0 + 7_200)
    incremental = Nabu::Store::RebuildRuns.start!(@ledger, mode: "incremental", planned_stages: [], git_sha: "a",
                                                           pid: 1, at: T0 + 86_400)
    Nabu::Store::RebuildRuns.complete!(@ledger, incremental, at: T0 + 86_460)
    Nabu::Store::RebuildRuns.start!(@ledger, mode: "full", planned_stages: [], git_sha: "a", pid: 1,
                                             at: T0 + (2 * 86_400)) # died: never completed

    last = preflight.forecast.last_full

    assert_in_delta 7_200.0, last.seconds, 0.001, "the newest COMPLETED full run — not incremental, not dead"
    assert_match(/last completed full rebuild: 2h wall \(started 2026-11-20\)/,
                 P.render(preflight.report).join("\n"))
  end

  def test_the_render_names_the_unpriced_stages_and_every_stage_on_the_full_view
    record("pap", "load", 60)
    lines = P.render(preflight.report)

    assert_match(/price: ~1m summed over 1 of \d+ stages .* UNPRICED/, lines[1])
    assert_includes lines, "      #{'load pap'.ljust(34)} ~1m"
    assert_includes lines, "      #{'load cdli'.ljust(34)} unpriced"
    short = P.render(preflight.report, stages: false).join("\n")
    assert_match(/heaviest 1:/, short)
    refute_match(/load cdli/, short, "the short view shows priced stages only")
  end

  # -- the disk ---------------------------------------------------------------

  def test_drop_first_arithmetic_counts_the_freed_bytes_with_their_sidecars
    write_bytes(catalog, 4_000)
    write_bytes("#{catalog}-wal", 1_000)
    write_bytes(fulltext, 3_000)
    write_bytes(File.join(@db_dir, "links.sqlite3"), 50_000) # rewritten in place, never dropped

    disk = preflight(free: 100_000).disk

    assert_equal 8_000, disk.drop_bytes
    assert_equal 108_000, disk.available
    refute disk.short?
    refute disk.tight?
    assert_empty @holder_calls, "free space alone covers the build: no holder probe at all"
  end

  def test_a_shortfall_blocks_and_a_tight_fit_only_warns
    write_bytes(catalog, 8_000)

    short = preflight(free: 0, holders: [[42, "nabu-mcp", catalog]]).report
    assert short.disk.short?, "the drop frees nothing while a reader pins the file"
    assert_equal 1, @holder_calls.size, "the run depends on the freed bytes: holders are probed"
    assert_match(/disk: the fresh build needs/, short.blockers.join)
    assert_match(/pid 42 \(nabu-mcp\) holds catalog\.sqlite3 open/, P.render(short).join("\n"))

    tight = preflight(free: 1_000).report
    assert tight.disk.tight?
    refute tight.blocked?, "inside the declared margin is a warning, never a refusal"
    assert_match(/inside the margin/, P.render(tight).join("\n"))
  end

  # The library's own reader servers pinning the dropped files: the
  # verdict names them from the process table (pid, command, bytes
  # held), says what is available once they stop, and gives the one
  # command that frees it.
  def test_a_shortfall_from_pinned_readers_names_them_and_the_command_that_frees_it
    write_bytes(catalog, 8_000)
    write_bytes(fulltext, 2_000)
    ps = "4683 ruby /lib/x/bin/nabu mcp\n23722 ruby bin/nabu server --port 8790\n"

    report = preflight(free: 0, ps_text: ps,
                       holders: [[4683, "ruby", catalog], [4683, "ruby", fulltext], [23_722, "ruby", catalog]]).report

    assert report.disk.short?
    blocker = report.blockers.grep(/\Adisk:/).first
    assert_match(/9\.8 KB of the dropped files stay pinned by pid 4683 \(`nabu mcp`, holds 9\.8 KB\) and /, blocker)
    assert_match(/pid 23722 \(`nabu server --port 8790`, holds 7\.8 KB\)/, blocker)
    assert_match(/with them stopped 9\.8 KB is available at the drop/, blocker)
    assert_match(/a plain `nabu rebuild` stops them itself and starts the servers again at its end/, blocker,
                 "the library's own readers: the rebuild stops them")
    assert_equal [4683, 23_722], report.readers_to_stop.map(&:pid)
    assert_match(/verdict: BLOCKED — disk: .*--keep-readers refuses instead/, P.render(report).last)
  end

  # A holder that is not one of the library's own reader servers is
  # only named, with a plain kill as the remedy; the rebuild never offers
  # to stop it.
  def test_a_foreign_holder_is_named_with_a_kill_and_never_offered_for_stopping
    write_bytes(catalog, 8_000)

    report = preflight(free: 0, ps_text: "555 /usr/bin/python3 browse.py\n",
                       holders: [[555, "python3", catalog]]).report

    blocker = report.blockers.grep(/\Adisk:/).first
    assert_match(%r{pinned by pid 555 \(`/usr/bin/python3 browse\.py`, holds 7\.8 KB\)}, blocker)
    assert_match(/run `kill 555`/, blocker)
    refute_match(/--keep-readers/, blocker)
    assert_empty report.readers_to_stop
  end

  # Readers are offered for stopping only when stopping them is what
  # clears the run: not when a writer blocks it anyway, and not when a
  # foreign holder would still pin too much.
  def test_readers_are_offered_for_stopping_only_when_that_alone_clears_the_run
    write_bytes(catalog, 8_000)
    write_bytes(fulltext, 2_000)
    mixed = preflight(free: 0, ps_text: "7 ruby bin/nabu mcp\n555 python3 x.py\n",
                      holders: [[7, "ruby", fulltext], [555, "python3", catalog]]).report
    assert_empty mixed.readers_to_stop, "the foreign holder still pins the catalog"
    assert_match(/run `kill 7 555`/, mixed.blockers.join)

    writer = preflight(free: 0, ps_text: "7 ruby bin/nabu mcp\n8 ruby bin/nabu sync pap\n",
                       holders: [[7, "ruby", catalog]]).report
    assert writer.blocked?
    assert_empty writer.readers_to_stop, "a running sync blocks the rebuild whatever the readers do"
  end

  # A fresh box (a clone with a received copy, no db/ yet) drops nothing,
  # so "what it replaces" is zero and any disk passed. The need comes from
  # the carried record's figure of the reference box's databases.
  def test_a_box_with_no_database_takes_the_need_from_the_carried_record
    path = File.join(@dir, "reconstruction-manifest.yml")
    File.write(path, "schema: 1\ndb: {bytes: 40000}\ntrees: []\n")

    disk = preflight(free: 45_000, record_path: path).disk
    assert_equal 0, disk.drop_bytes
    assert_equal 40_000, disk.build_bytes
    assert_equal 50_000, disk.need
    assert disk.tight?, "inside the margin"

    report = preflight(free: 30_000, record_path: path).report
    assert report.blocked?, "a fresh box short of the build is refused"
    text = P.render(report).join("\n")
    assert_match(/no database here — nothing to drop; the build is estimated at ≈ 39\.1 KB \(the carried record: /,
                 text)
    assert_match(/verdict: BLOCKED — disk: the fresh build needs ≈ 39\.1 KB \(estimated: /, text)
    refute_match(/need ≈ 0 B/, text)
  end

  # Without that figure, the canonical trees the record lists (or, with no
  # record, canonical/ itself) times the stated ratio.
  def test_a_box_with_no_database_and_no_db_figure_estimates_from_canonical
    path = File.join(@dir, "reconstruction-manifest.yml")
    File.write(path, <<~YAML)
      schema: 1
      trees:
        - {path: "canonical/pap", source: "pap", bytes: 10000}
        - {path: "local", kind: "instance", bytes: 99999}
    YAML
    disk = preflight(record_path: path).disk
    assert_equal (10_000 * P::CANONICAL_RATIO).round, disk.build_bytes
    assert_match(/canonical trees the carried record lists × #{P::CANONICAL_RATIO}/, disk.fresh.basis)

    write_bytes(File.join(@canonical, "blob"), 200_000)
    bare = preflight(record_path: File.join(@dir, "absent.yml")).disk
    assert_operator bare.build_bytes, :>=, (200_000 * P::CANONICAL_RATIO).round
    assert_match(%r{canonical/ here × #{P::CANONICAL_RATIO}}, bare.fresh.basis)
  end

  def test_a_box_with_a_database_keeps_what_it_replaces
    write_bytes(catalog, 4_000)
    path = File.join(@dir, "reconstruction-manifest.yml")
    File.write(path, "schema: 1\ndb: {bytes: 40000}\ntrees: []\n")

    disk = preflight(record_path: path).disk
    assert_nil disk.fresh
    assert_equal 4_000, disk.build_bytes
  end

  def test_lsof_field_output_parses_into_pid_command_path_rows
    out = "p101\ncruby\nf12\np202\ncnabu-mcp\n"
    assert_equal [[101, "ruby", "/db/catalog.sqlite3"], [202, "nabu-mcp", "/db/catalog.sqlite3"]],
                 P.holder_rows(out, "/db/catalog.sqlite3")
  end

  def test_unreadable_free_space_is_said_not_guessed
    write_bytes(catalog, 10)
    report = preflight(free: nil).report

    refute report.blocked?
    assert_match(/free space unreadable \(df\)/, P.render(report).join("\n"))
  end

  # -- the writers ------------------------------------------------------------

  def test_a_held_catalog_write_window_is_a_named_blocker
    handle = Nabu::CatalogWriteLock.acquire(db_dir: @db_dir, slug: "pap", announce: ->(_) {})
    report = preflight.report

    assert report.blocked?
    assert_match(/catalog write window: held by pap \(pid #{Process.pid}, held \d+s\)/, report.blockers.join)
  ensure
    handle&.release
  end

  def test_a_free_write_window_and_an_absent_lock_file_are_clear_and_untouched
    assert_empty preflight.writers
    refute File.exist?(File.join(@db_dir, Nabu::CatalogWriteLock::FILENAME)), "a probe never mints the lock file"

    Nabu::CatalogWriteLock.hold(db_dir: @db_dir, slug: "pap", announce: ->(_) {}) { nil } # leaves a free file
    assert_empty preflight.writers
  end

  def test_a_held_fetch_lock_names_the_source_being_fetched
    found = nil
    Nabu::FetchLock.hold(canonical_dir: @canonical, slug: "ndl") { found = preflight.writers }

    assert_equal ["fetch lock"], found.map(&:kind)
    assert_match(/ndl is being fetched \(a sync or trickle runner, pid #{Process.pid}\)/, found.first.detail)
    assert_empty preflight.writers, "released after the fetch"
  end

  # A trickle runner holds the fetch lock for days but only fetches — it
  # never loads, so it is not a catalog writer and must not block an
  # hours-long rebuild. It is named, with the consequence, and the verdict
  # stays CLEAR; a fetching SYNC (no trickle pidfile) still blocks.
  def test_a_trickle_runners_fetch_lock_is_named_but_does_not_block
    trickle_dir = File.join(@dir, "trickle")
    FileUtils.mkdir_p(trickle_dir)
    File.write(File.join(trickle_dir, "ndl.pid"), "#{Process.pid}\n")
    report = nil
    Nabu::FetchLock.hold(canonical_dir: @canonical, slug: "ndl") do
      report = preflight(trickle_dir: trickle_dir).report
    end

    assert_equal ["trickle crawl"], report.writers.map(&:kind)
    refute report.writers.first.blocking
    assert_match(/ndl .*only fetches, never loads/, report.writers.first.detail)
    assert_empty report.blockers
    refute_predicate report, :blocked?
  end

  def test_a_fetch_lock_without_its_trickle_pidfile_still_blocks
    trickle_dir = File.join(@dir, "trickle")
    FileUtils.mkdir_p(trickle_dir)
    File.write(File.join(trickle_dir, "ndl.pid"), "999999\n") # some other pid: not this lock's holder
    found = nil
    Nabu::FetchLock.hold(canonical_dir: @canonical, slug: "ndl") { found = preflight(trickle_dir: trickle_dir).writers }

    assert_equal ["fetch lock"], found.map(&:kind)
    assert found.first.blocking
  end

  def test_writer_processes_come_from_the_process_table
    ps = <<~PS
      101 ruby bin/nabu sync pap
      102 ruby bin/nabu rebuild --dry-run
      103 ruby bin/nabu search wrath
      104 /usr/bin/ruby #{@dir}/bin/nabu index refresh ndl
      #{Process.pid} ruby bin/nabu rebuild
    PS
    writers = preflight(ps_text: ps).writers

    refresh = "pid 104: /usr/bin/ruby #{@dir}/bin/nabu index refresh ndl"[0, 109] # the command shown to 100 chars
    assert_equal ["pid 101: ruby bin/nabu sync pap", refresh],
                 writers.map(&:detail), "dry runs, readers and the run itself are not writers"
    assert_match(/verdict: BLOCKED — writer process: pid 101/, P.render(preflight(ps_text: ps).report).last)
  end

  # The process table is the whole machine's: a writer running from
  # another checkout — by its script's absolute path, or a relative one
  # read against its working directory — writes that checkout's library,
  # not this one, and is named without blocking. A writer whose checkout
  # cannot be told, or whose checkout's db/ is this library's, blocks.
  def test_a_writer_in_another_checkout_is_named_but_does_not_block
    sibling = File.join(@dir, "sibling")
    linked = File.join(@dir, "linked")
    FileUtils.mkdir_p([File.join(sibling, "db"), linked])
    File.symlink(@db_dir, File.join(linked, "db"))
    ps = <<~PS
      201 ruby #{sibling}/bin/nabu sync pap
      202 ruby bin/nabu sync cdli
      203 ruby bin/nabu index refresh pap
      204 ruby bin/nabu sync ndl
      205 nabu sync tla
    PS
    writers = preflight(ps_text: ps, cwds: { 202 => sibling, 203 => nil, 204 => linked }).writers

    by_pid = writers.to_h { |writer| [writer.detail[/pid (\d+)/, 1].to_i, writer] }
    assert_equal [201, 202, 203, 204, 205], by_pid.keys.sort
    refute by_pid[201].blocking, "an absolute script path in another checkout"
    refute by_pid[202].blocking, "a relative script run from another checkout"
    assert_match(/another checkout/, by_pid[201].kind)
    assert by_pid[203].blocking, "a working directory that cannot be read blocks"
    assert by_pid[204].blocking, "another checkout whose db/ is this library"
    assert by_pid[205].blocking, "a command whose script path is unknown blocks"
    cwds = { 202 => sibling, 203 => nil, 204 => linked }
    assert_match(/verdict: BLOCKED — writer process: pid 203/, P.render(preflight(ps_text: ps, cwds: cwds).report).last)
    assert_equal "  verdict: CLEAR — nothing blocks the rebuild",
                 P.render(preflight(ps_text: "201 ruby #{sibling}/bin/nabu sync pap\n").report).last
  end

  def test_a_clear_box_reads_clear
    assert_equal "  verdict: CLEAR — nothing blocks the rebuild", P.render(preflight.report).last
  end

  # -- the overlap table ------------------------------------------------------

  # Each probed writer is classed (catalog writer / index writer / rebuild /
  # fetch-only) and its blocking answer is the overlap table's — the same
  # answers the preflight always gave.
  def test_every_probed_writer_class_blocks_by_the_overlap_table
    ps = <<~PS
      101 ruby bin/nabu sync pap
      104 ruby bin/nabu index maintain
      105 ruby bin/nabu rebuild
    PS
    writers = preflight(ps_text: ps).writers
    assert_equal %i[catalog_writer index_writer rebuild], writers.map(&:run_class)
    assert(writers.all?(&:blocking))
    writers.each do |writer|
      refute Nabu::Ops::RunAdmission.admits_class?(starting: "rebuild", live_class: writer.run_class)
    end
  end

  def card(kind, scope, pid: Process.pid)
    Nabu::Ops::RunCards::Card.new(id: "20261120T000000Z-#{kind}-#{scope}-#{pid}", kind: kind, scope: scope,
                                  pid: pid, state: "running", recorded_state: "running", started_at: T0,
                                  heartbeat_at: T0, finished_at: nil, log: nil, price_seconds: nil, price_note: nil,
                                  started_by: "owner", exit_status: nil, result: nil, heartbeat_every: nil,
                                  path: "/x")
  end

  def carded_preflight(cards)
    P.new(db_dir: @db_dir, catalog_path: catalog, fulltext_path: fulltext, canonical_dir: @canonical,
          slugs: %w[pap], ledger: @ledger, free_bytes: ->(_dir) { 10_000_000 }, holders: ->(_) { [] },
          ps_output: -> { "" }, own_pids: [Process.pid], live_runs: -> { cards })
  end

  # A live side-store run card (vectors, lemma shelf) is a writer no lock
  # or process pattern names: the table refuses the rebuild beside it.
  def test_a_live_side_store_run_card_blocks
    report = carded_preflight([card("embed", "corpus")]).report
    assert_equal ["run card"], report.writers.map(&:kind)
    assert report.blocked?
    assert_match(/an embed of corpus is running \(pid #{Process.pid}, run card /, report.blockers.first)
  end

  # Crawl, catalog, index and rebuild cards are already seen by the lock and
  # process probes; the cards add nothing for them (no double count).
  def test_cards_of_probed_classes_add_no_writer
    cards = [card("crawl", "ndl"), card("rebuild", "corpus"), card("sync", "pap"), card("index", "pap")]
    assert_empty carded_preflight(cards).report.writers
  end
end
