# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "stringio"
require "json"
require "open3"
require "yaml"
require "logger"
require "nabu/ops/run_roster"

# The roster of every known paced long run (Nabu::Ops::RunRoster): one row
# per registered source whose adapter declares paced crawls, whatever this
# box holds for it — the trickle state files (local/trickle/), the crawl
# ledger's last slice (canonical/<slug>/), the run cards and the owner's
# run approvals. Read-only and quasi-instant: no scan of canonical/.
class RunRosterTest < Minitest::Test
  PC = Nabu::PacedCrawl
  R = Nabu::Ops::RunRoster

  def self.spec(name, suspended: nil, parked: nil)
    PC::Spec.new(name: name, ledger_file: ".#{name}.json", classes: { denied: "denied" }, delay: 1, slice: 5,
                 schedule: PC::Schedule.new(cadence: :per_phase, slices_per_phase: 3, stop_after_zero_slices: 3,
                                            suspended: suspended, parked: parked))
  end

  # The adapter's paced-lane seam over every declared Spec: real engines
  # whose universe and held? oracle would raise if the roster scanned.
  module PacedLanes
    def paced_crawls(workdir, progress: nil)
      specs = self.class.constants(false).map { |name| self.class.const_get(name, false) }.grep(PC::Spec)
      specs.to_h do |spec|
        [spec.name, PC::Engine.new(spec: spec, dir: workdir, progress: progress,
                                   universe: -> { raise "the roster must not scan the universe" },
                                   held: ->(_) { raise "the roster must not scan held payloads" },
                                   fetch_one: ->(_) { raise "no network" },
                                   releases: self.class.const_defined?(:RELEASES, false) ? self.class::RELEASES : [])]
      end
    end
  end

  class RunningAdapter
    include PacedLanes

    LANE = RunRosterTest.spec("running")
  end

  class StoppedAdapter
    include PacedLanes

    LANE = RunRosterTest.spec("stopped")
  end

  class DiedAdapter
    include PacedLanes

    LANE = RunRosterTest.spec("died")
  end

  class CompleteAdapter
    include PacedLanes

    LANE = RunRosterTest.spec("complete")
  end

  class SuspendedAdapter
    include PacedLanes

    LANE = RunRosterTest.spec("suspended", suspended: "await upstream OCR serving")
  end

  class ParkedAdapter
    include PacedLanes

    LANE = RunRosterTest.spec("parked", parked: "on the operator's word until the cone is decided")
  end

  class NeverAdapter
    include PacedLanes

    LANE = RunRosterTest.spec("never")
  end

  class IdleAdapter
    include PacedLanes

    LANE = RunRosterTest.spec("idle")
  end

  # A lane declaring a one-time release of its "denied" ids 2 and 3.
  class ReleasingAdapter
    include PacedLanes

    LANE = RunRosterTest.spec("releasing")
    RELEASES = [PC::Release.new(name: "rule-1", ledger_class: "denied", select: ->(id) { %w[2 3].include?(id) },
                                note: "re-asking %<count>d")].freeze
  end

  # Not a paced source: never on the roster.
  class PlainAdapter
    NAME = "plain"
  end

  LIVE_PID = 4242
  DEAD_PID = 5151
  STOP_REASON = "3 consecutive zero-yield slice(s) — the declared budget (stop_after_zero_slices: 3); " \
                "read the last slice report before restarting"

  def setup
    @root = Dir.mktmpdir("run-roster")
    @canonical = File.join(@root, "canonical")
    @local = File.join(@root, "local")
    @alive = ->(pid) { pid == LIVE_PID }
  end

  def teardown = FileUtils.rm_rf(@root)

  def entry(slug, klass)
    Nabu::SourceRegistry::Entry.new(slug: slug, adapter_class_name: klass.name, wired: true, sync_policy: "manual")
  end

  def registry(*pairs)
    Nabu::SourceRegistry.new(pairs.map { |slug, klass| entry(slug, klass) })
  end

  def roster(reg) = R.new(registry: reg, canonical_dir: @canonical, local_dir: @local, alive: @alive)

  def trickle(slug, log: nil, pid: nil)
    dir = File.join(@local, "trickle")
    FileUtils.mkdir_p(dir)
    File.write(File.join(dir, "#{slug}.log"), log) if log
    File.write(File.join(dir, "#{slug}.pid"), "#{pid}\n") if pid
  end

  def last_slice(slug, lane, at:, classification: "yield", held: [10, 12], remaining: [8, 6], census: nil)
    dir = File.join(@canonical, slug)
    FileUtils.mkdir_p(dir)
    slice = { "at" => at, "classification" => classification, "held" => { "before" => held[0], "after" => held[1] },
              "remaining" => { "before" => remaining[0], "after" => remaining[1] } }
    slice["census"] = census if census
    File.write(File.join(dir, ".#{lane}.json"), JSON.generate("denied" => [], "last_slice" => slice))
  end

  def cards = Nabu::Ops::RunCards.new(dir: Nabu::Ops::RunCards.dir(@local), alive: @alive)

  def approvals = Nabu::Ops::RunApprovals.new(dir: Nabu::Ops::RunApprovals.dir(@local), alive: @alive)

  def approve(scope, hours: 240)
    RunRequestSeed.answered!(approvals, kind: "crawl", scope: scope, hours: hours, words: "keep it going")
  end

  def row(reg, slug) = roster(reg).rows.find { |each| each.slug == slug }

  # -- states ------------------------------------------------------------------

  def test_a_declared_source_with_no_state_files_and_no_ledger_reads_never_run
    reg = registry(["never", NeverAdapter], ["plain", PlainAdapter])
    rows = roster(reg).rows
    assert_equal ["never"], rows.map(&:slug), "only paced-crawl sources are on the roster"
    never = rows.first
    assert_equal "never-run", never.state
    assert_nil never.held
    assert_nil never.remaining
    assert_equal "bin/nabu runs start crawl never", never.start_command
    assert_nil never.stop_command
    refute_path_exists File.join(@local, "trickle"), "the roster writes nothing"
  end

  def test_a_crawl_ledger_without_trickle_files_reads_idle_with_the_last_slice_as_its_event
    last_slice("idle", "idle", at: "2026-11-30T08:00:00Z", held: [3, 7], remaining: [9, 5])
    idle = row(registry(["idle", IdleAdapter]), "idle")
    assert_equal "idle", idle.state
    assert_equal [7, 5], [idle.held, idle.remaining]
    assert_equal Time.utc(2026, 11, 30, 8), idle.last_event_at
    assert_match(/slice idle: yield, \+4 held/, idle.last_event)
    assert_equal "bin/nabu runs start crawl idle", idle.start_command
  end

  def test_a_live_runner_reads_running_with_its_card_stop_command
    trickle("running", pid: LIVE_PID,
                       log: "2026-12-06T09:00:00Z START running/running (pid 4242): held 10, remaining 8 — " \
                            "delay 1s/request, slice 5\n")
    last_slice("running", "running", at: "2026-12-06T08:00:00Z")
    id = cards.start!(kind: "crawl", scope: "running", pid: LIVE_PID, started_by: "owner")
    running = row(registry(["running", RunningAdapter]), "running")
    assert_equal "running", running.state
    assert_equal LIVE_PID, running.pid
    assert_equal id, running.run_card
    assert_equal "bin/nabu runs stop #{id}", running.stop_command
    assert_nil running.start_command
    assert_match(/already running/, running.no_start)
    assert_match(/\ASTART running/, running.last_event)
    assert_equal Time.utc(2026, 12, 6, 9), running.last_event_at
  end

  # Mid-slice, the ledger freezes at the last slice; a BEAT line newer
  # than it carries the fresher numbers (one-lane source).
  def test_a_running_crawl_reads_a_beat_newer_than_its_last_slice
    trickle("running", pid: LIVE_PID,
                       log: "2026-12-06T09:10:00Z BEAT running/running #2: 10 request(s) this slice, +4 held this " \
                            "slice, held 16, remaining 2\n")
    last_slice("running", "running", at: "2026-12-06T09:00:00Z")
    running = row(registry(["running", RunningAdapter]), "running")
    assert_equal [16, 2, "log"], [running.held, running.remaining, running.counts_from]

    last_slice("running", "running", at: "2026-12-06T09:20:00Z")
    running = row(registry(["running", RunningAdapter]), "running")
    assert_equal [12, 6, "ledger"], [running.held, running.remaining, running.counts_from]
  end

  # A pidfile left behind outlives an older run's SUMMARY: the newest run
  # died, whatever the previous one said.
  def test_a_stale_pidfile_beside_an_older_summary_still_reads_died
    trickle("died", pid: DEAD_PID, log: "2026-12-01T10:00:00Z SUMMARY died: 1 slice(s), +0 held, held 1, " \
                                        "remaining 1, 1s — stop requested\n2026-12-02T10:00:00Z START died/died " \
                                        "(pid 5151): held 1, remaining 1\n")
    assert_equal "died", row(registry(["died", DiedAdapter]), "died").state
  end

  def test_a_live_runner_without_a_card_stops_through_the_rake_task
    trickle("running", pid: LIVE_PID, log: "2026-12-06T09:00:00Z START running/running (pid 4242): held 1\n")
    running = row(registry(["running", RunningAdapter]), "running")
    assert_equal %(bundle exec rake "trickle:stop[running]"), running.stop_command
  end

  def test_a_finished_runner_reads_stopped_with_the_summarys_own_reason
    trickle("stopped", log: "2026-12-01T10:00:00Z STOP stopped: #{STOP_REASON}\n" \
                            "2026-12-01T10:00:00Z SUMMARY stopped: 4 slice(s), +0 held, held 12, remaining 6, " \
                            "2h0m — #{STOP_REASON}\n")
    last_slice("stopped", "stopped", at: "2026-12-01T09:59:00Z", classification: "upstream_refusing")
    stopped = row(registry(["stopped", StoppedAdapter]), "stopped")
    assert_equal "stopped", stopped.state
    assert_equal STOP_REASON, stopped.reason
    assert_equal [12, 6], [stopped.held, stopped.remaining]
    assert_match(/\ASUMMARY stopped/, stopped.last_event)
    assert_equal "bin/nabu runs start crawl stopped", stopped.start_command
  end

  def test_a_pidfile_whose_process_is_gone_reads_died
    trickle("died", pid: DEAD_PID, log: "2026-12-02T10:00:00Z SLICE died/died #1 [yield]: +2 held, held 12, " \
                                        "remaining 6 (2 asked)\n")
    died = row(registry(["died", DiedAdapter]), "died")
    assert_equal "died", died.state
    assert_equal DEAD_PID, died.pid
    assert_match(/pid #{DEAD_PID} gone without its SUMMARY line/, died.reason)
    assert_equal "bin/nabu runs start crawl died", died.start_command
  end

  def test_a_ledger_marking_the_cone_exhausted_reads_complete_and_no_start_applies
    trickle("complete", log: "2026-12-03T10:00:00Z SUMMARY complete: 2 slice(s), +4 held, held 20, remaining 0, " \
                             "1m — cone end — every lane exhausted\n")
    last_slice("complete", "complete", at: "2026-12-03T10:00:00Z", classification: "cone_exhausted",
                                       held: [20, 20], remaining: [0, 0])
    complete = row(registry(["complete", CompleteAdapter]), "complete")
    assert_equal "complete", complete.state
    assert_nil complete.start_command
    assert_match(/cone exhausted/, complete.no_start)
  end

  # A slice over an EMPTY census (a never-synced source whose list was
  # never fetched: nothing held, nothing to select) is no cone end: the
  # source is not complete and a start applies (the start seeds the list).
  def test_a_slice_over_an_empty_census_never_reads_complete
    trickle("complete", log: "2026-12-12T03:12:41Z SUMMARY complete: 1 slice(s), +0 held, held 0, remaining 0, " \
                             "5.0s — cone end — every lane exhausted\n")
    last_slice("complete", "complete", at: "2026-12-12T03:12:41Z", classification: "cone_exhausted",
                                       held: [0, 0], remaining: [0, 0], census: 0)
    row = row(registry(["complete", CompleteAdapter]), "complete")
    refute_equal "complete", row.state, "nothing held and no census is no finished crawl"
    assert_equal "bin/nabu runs start crawl complete", row.start_command
    assert_nil row.no_start
  end

  # A declared release not yet run reopens a cone the last slice recorded
  # exhausted: read off the ledger alone (the engine's universe and held?
  # raise here), nothing written — the release itself runs with the next
  # slice.
  def test_a_pending_release_reopens_an_exhausted_cone_without_writing
    last_slice("releasing", "releasing", at: "2026-12-13T00:02:45Z", classification: "cone_exhausted",
                                         held: [20, 20], remaining: [0, 0], census: 23)
    path = File.join(@canonical, "releasing", ".releasing.json")
    File.write(path, JSON.generate(JSON.parse(File.read(path)).merge("denied" => %w[1 2 3])))
    before = File.read(path)
    row = row(registry(["releasing", ReleasingAdapter]), "releasing")
    assert_equal "idle", row.state
    assert_equal 2, row.remaining, "the ids the pending release hands back"
    assert_equal "bin/nabu runs start crawl releasing", row.start_command
    assert_equal before, File.read(path), "the roster writes nothing"

    File.write(path, JSON.generate(JSON.parse(before).merge("released" => { "rule-1" => { "released" => 2 } })))
    assert_equal "complete", row(registry(["releasing", ReleasingAdapter]), "releasing").state,
                 "a recorded release is spent"
  end

  # A release that ran outdates the persisted report in place ("reopened"):
  # the cone reads open until the next slice reports.
  def test_a_reopened_last_slice_never_reads_complete
    last_slice("complete", "complete", at: "2026-12-13T00:02:45Z", classification: "cone_exhausted",
                                       held: [20, 20], remaining: [0, 3], census: 23)
    path = File.join(@canonical, "complete", ".complete.json")
    doc = JSON.parse(File.read(path))
    doc["last_slice"]["reopened"] = { "release" => "rule-1", "class" => "denied", "released" => 3 }
    File.write(path, JSON.generate(doc))
    row = row(registry(["complete", CompleteAdapter]), "complete")
    assert_equal "idle", row.state
    assert_equal 3, row.remaining
  end

  def test_a_declared_suspension_reads_suspended_with_its_reason_and_no_start
    suspended = row(registry(["suspended", SuspendedAdapter]), "suspended")
    assert_equal "suspended", suspended.state
    assert_equal "await upstream OCR serving", suspended.reason
    assert_nil suspended.start_command
    assert_match(/suspended by declaration: await upstream OCR serving/, suspended.no_start)
  end

  # A crawl parked on the operator's word is its own declared state: the
  # roster shows it with its reason and offers no start.
  def test_a_declared_parking_reads_parked_with_its_reason_and_no_start
    parked = row(registry(["parked", ParkedAdapter]), "parked")
    assert_equal "parked", parked.state
    assert_equal "on the operator's word until the cone is decided", parked.reason
    assert_nil parked.start_command
    assert_match(/parked by declaration \(the operator's word\): on the operator's word until the cone is decided/,
                 parked.no_start)
    assert_match(/1 parked\z/, R.summary_line([parked]))
  end

  def test_held_and_remaining_are_unknown_without_a_ledger_and_never_scanned
    trickle("stopped", log: "2026-12-01T10:00:00Z SUMMARY stopped: 1 slice(s), +0 held, held 1, remaining 1, " \
                            "1s — stop requested\n")
    stopped = row(registry(["stopped", StoppedAdapter]), "stopped")
    assert_nil stopped.held
    assert_match(/held unknown, remaining unknown/, R.render(roster(registry(["stopped", StoppedAdapter])).rows))
  end

  # -- the unloaded backlog ------------------------------------------------------

  # The run ledger with one landed load of +slug+ begun at +started+.
  def ledger_reader(slug, started)
    path = File.join(@root, "history.sqlite3")
    ledger = Nabu::Store::Ledger.open!(path)
    if started
      ledger[:runs].insert(source_slug: slug, kind: "sync", started_at: started.getlocal,
                           loaded_at: (started + 60).getlocal, finished_at: (started + 60).getlocal,
                           status: "succeeded")
    end
    ledger.disconnect
    -> { Nabu::Store.connect(path, readonly: true) }
  end

  def backlog_roster(reg, ledger, index_state: nil)
    R.new(registry: reg, canonical_dir: @canonical, local_dir: @local, alive: @alive, ledger: ledger,
          index_state: index_state)
  end

  STOPPED_LOG = "2026-12-01T09:00:00Z SLICE stopped/stopped #1 [yield]: +2 held, held 10, remaining 8 (2 asked)\n" \
                "2026-12-01T10:00:00Z SUMMARY stopped: 2 slice(s), +4 held, held 12, remaining 6, 1h — " \
                "#{STOP_REASON}\n".freeze

  # Held against held: what the source held when its last load began
  # (the log's newest count before it) against what it holds now.
  def test_the_backlog_is_what_was_fetched_since_the_last_load_began_with_the_load_command
    trickle("stopped", log: STOPPED_LOG)
    last_slice("stopped", "stopped", at: "2026-12-01T10:00:00Z", held: [10, 12])
    reg = registry(["stopped", StoppedAdapter])
    roster = backlog_roster(reg, ledger_reader("stopped", Time.utc(2026, 12, 1, 9, 30)))
    stopped = roster.row("stopped")

    assert_equal [2, true], [stopped.unloaded.unloaded, stopped.unloaded.exact]
    assert_equal "bin/nabu runs start load stopped", stopped.load_command
    lines = R.render(roster.rows).lines(chomp: true)
    assert_match(/\A  stopped +stopped +held 12, remaining 6 · unloaded 2 +approval: none\z/, lines[1])
    assert_match(%r{\A      start: bin/nabu runs start crawl stopped · load: bin/nabu runs start load stopped · stop},
                 lines[2])
    json = stopped.to_json_h
    assert_equal [2, true, "2026-12-01T09:30:00Z", "bin/nabu runs start load stopped"],
                 json.values_at("unloaded", "unloaded_exact", "last_load_at", "load_command")
    assert_match(/^unloaded: +unloaded 2 since the last load \(begun 2026-12-01T09:30:00Z\)$/, R.detail(stopped))
    refute_path_exists File.join(@local, "trickle", "stopped.held.json"), "the roster writes nothing"
  end

  def test_a_source_loaded_after_its_last_fetch_reads_all_loaded_and_hints_no_load
    trickle("stopped", log: STOPPED_LOG)
    last_slice("stopped", "stopped", at: "2026-12-01T10:00:00Z", held: [10, 12])
    roster = backlog_roster(registry(["stopped", StoppedAdapter]),
                            ledger_reader("stopped", Time.utc(2026, 12, 1, 11)))
    stopped = roster.row("stopped")
    assert_equal 0, stopped.unloaded.unloaded
    assert_nil stopped.load_command
    assert_match(/held 12, remaining 6 · all loaded /, R.render(roster.rows))
  end

  # The 2026-12-08 roster read "all loaded" over a source whose index
  # slice a killed writer had left pending. Loaded is not indexed: the row
  # says which state the slice is in and names the one command that heals.
  def test_a_loaded_source_whose_index_slice_is_pending_or_behind_never_reads_all_loaded
    trickle("stopped", log: STOPPED_LOG)
    last_slice("stopped", "stopped", at: "2026-12-01T10:00:00Z", held: [10, 12])
    reg = registry(["stopped", StoppedAdapter])
    ledger = ledger_reader("stopped", Time.utc(2026, 12, 1, 11))

    { "pending" => /index PENDING \(a killed or crashed index step\)/,
      "behind" => /index BEHIND \(loaded rows not yet indexed\)/ }.each do |state, words|
      roster = backlog_roster(reg, ledger, index_state: ->(_slug) { state })
      row = roster.row("stopped")
      lines = R.render(roster.rows).lines(chomp: true)

      refute_match(/all loaded/, lines[1], "#{state}: loaded is not indexed")
      assert_match(/held 12, remaining 6 · loaded · /, lines[1])
      assert_match(words, lines[1])
      assert_match(%r{\A {6}start: bin/nabu runs start crawl stopped · heal: bin/nabu index refresh stopped · },
                   lines[2])
      assert_equal [state, "bin/nabu index refresh stopped"], row.to_json_h.values_at("index_state", "heal_command")
      assert_match(%r{^index: +.* — heal: bin/nabu index refresh stopped$}, R.detail(row))
    end

    current = backlog_roster(reg, ledger, index_state: ->(_slug) {})
    assert_match(/held 12, remaining 6 · all loaded /, R.render(current.rows))
    refute_match(/heal:/, R.render(current.rows))
  end

  # The default probe reads the box's own stores (read-only): a pending
  # marker reads pending; no index file reads current.
  def test_the_index_reader_probes_the_pending_marker_and_the_missing_index
    fulltext_path = File.join(@root, "fulltext.sqlite3")
    catalog_path = File.join(@root, "catalog.sqlite3")
    reader = R.index_reader(fulltext_path: fulltext_path, catalog_path: catalog_path)
    assert_nil reader.call("stopped"), "no index on the box: nothing to claim"

    catalog = Nabu::Store.connect(catalog_path)
    Nabu::Store.migrate!(catalog)
    catalog.disconnect
    fulltext = Nabu::Store.connect_fulltext(fulltext_path)
    Nabu::Store::Indexer.mark_slice_pending!(fulltext, "stopped")
    fulltext.disconnect

    assert_equal "pending", reader.call("stopped")
    assert_nil reader.call("other"), "a source with no live rows and no marker is current"
  end

  # The roster probes every paced source on each render: its behind probe
  # must never count (or join-walk) the source's passages — the count over
  # a multi-million-row source took seconds per source (live: 52 s a roster).
  def test_the_index_reader_never_counts_the_sources_passages
    fulltext_path = File.join(@root, "fulltext.sqlite3")
    catalog_path = File.join(@root, "catalog.sqlite3")
    catalog = Nabu::Store.connect(catalog_path)
    Nabu::Store.migrate!(catalog)
    source = catalog[:sources].insert(slug: "stopped", name: "S", adapter_class: "X", license_class: "open")
    document = catalog[:documents].insert(source_id: source, urn: "urn:d", content_sha256: "x")
    fulltext = Nabu::Store.connect_fulltext(fulltext_path)
    Nabu::Store::Indexer.rebuild!(catalog: catalog, fulltext: fulltext)
    fulltext.disconnect
    catalog[:passages].insert(document_id: document, urn: "urn:d:1", sequence: 0, text: "a", text_normalized: "a",
                              content_sha_raw: "x")
    catalog.disconnect

    log = StringIO.new
    connect = Nabu::Store.method(:connect)
    # A hand-rolled stub: minitest 6 ships no minitest/mock.
    begin
      Nabu::Store.singleton_class.define_method(:connect) do |*args, **opts|
        connect.call(*args, **opts).tap { |db| db.loggers << Logger.new(log) }
      end
      state = R.index_reader(fulltext_path: fulltext_path, catalog_path: catalog_path).call("stopped")
    ensure
      Nabu::Store.singleton_class.define_method(:connect, connect)
    end

    assert_equal "behind", state, "the loaded row was never indexed"
    assert_match(/passages/, log.string, "the probe read the catalog")
    refute_match(/count\(/i, log.string)
    refute_match(/JOIN/i, log.string)
  end

  # A complete crawl owes its load all the same; a running one loads
  # itself (no hint); without a mark before the load the number is an
  # upper bound, marked as one.
  def test_the_load_hint_stands_beside_no_start_but_never_beside_a_running_crawl
    last_slice("complete", "complete", at: "2026-12-03T10:00:00Z", classification: "cone_exhausted",
                                       held: [20, 20], remaining: [0, 0])
    trickle("running", pid: LIVE_PID, log: "2026-12-06T09:00:00Z START running/running (pid 4242): held 10, " \
                                           "remaining 8 — delay 1s/request, slice 5\n")
    last_slice("running", "running", at: "2026-12-06T09:30:00Z", held: [10, 12])
    reg = registry(["complete", CompleteAdapter], ["running", RunningAdapter])
    roster = backlog_roster(reg, ledger_reader("other", Time.utc(2026, 12, 7)))

    complete = roster.row("complete")
    assert_equal [20, true], [complete.unloaded.unloaded, complete.unloaded.exact], "never loaded: all it holds"
    assert_match(%r{\A      no start: the crawl ledger .* · load: bin/nabu runs start load complete},
                 R.render(roster.rows).lines(chomp: true).find { |text| text.include?("no start: the crawl") })
    running = roster.row("running")
    assert_equal 12, running.unloaded.unloaded
    assert_nil running.load_command, "a running crawl loads itself"

    roster = backlog_roster(reg, ledger_reader("complete", Time.utc(2026, 12, 2)))
    assert_equal [20, false], roster.row("complete").unloaded.to_h.values_at(:unloaded, :exact)
    assert_match(/held 20, remaining 0 · unloaded ≤20/, R.render(roster.rows))
  end

  # The ndl-kotenseki row read "unloaded ≤73,090" with every title loaded:
  # no held count from before its last load. The catalog's document count
  # for the source (the documents reader: one aggregate row, no scan)
  # bounds it, so a fully loaded source reads all loaded and owes no load.
  def test_without_a_mark_the_catalogs_document_count_bounds_the_backlog
    last_slice("complete", "complete", at: "2026-12-03T10:00:00Z", classification: "cone_exhausted",
                                       held: [20, 20], remaining: [0, 0])
    reg = registry(["complete", CompleteAdapter])
    roster = R.new(registry: reg, canonical_dir: @canonical, local_dir: @local, alive: @alive,
                   ledger: ledger_reader("complete", Time.utc(2026, 12, 2)),
                   documents: ->(slug) { { "complete" => 20 }[slug] })
    complete = roster.row("complete")
    assert_equal [0, false], complete.unloaded.to_h.values_at(:unloaded, :exact)
    assert_nil complete.load_command
    assert_match(/held 20, remaining 0 · all loaded/, R.render(roster.rows))
  end

  def test_the_documents_reader_reads_the_sources_aggregate_row
    path = File.join(@root, "catalog.sqlite3")
    catalog = Sequel.sqlite(path)
    Nabu::Store.migrate!(catalog)
    id = catalog[:sources].insert(slug: "complete", name: "Complete", adapter_class: "TestAdapter",
                                  license_class: "open", enabled: true)
    catalog[:source_aggregates].insert(source_id: id, documents_count: 20, passages_count: 40, updated_at: Time.now)
    catalog.disconnect

    reader = R.documents_reader(catalog_path: path)
    assert_equal 20, reader.call("complete")
    assert_nil reader.call("absent")
    assert_nil R.documents_reader(catalog_path: File.join(@root, "none.sqlite3")).call("complete")
  end

  def test_without_a_run_ledger_reader_the_backlog_is_unmeasured
    trickle("stopped", log: STOPPED_LOG)
    last_slice("stopped", "stopped", at: "2026-12-01T10:00:00Z", held: [10, 12])
    stopped = row(registry(["stopped", StoppedAdapter]), "stopped")
    assert_nil stopped.unloaded
    assert_nil stopped.load_command
  end

  # -- approvals ----------------------------------------------------------------

  def test_an_approval_in_force_is_named_and_an_absent_one_says_none
    approve("stopped")
    reg = registry(["stopped", StoppedAdapter], ["never", NeverAdapter])
    stopped = row(reg, "stopped")
    assert stopped.approval.in_force
    assert_match(/\A\S+crawl-stopped/, stopped.approval.id)
    assert_match(/left/, stopped.approval.note)
    assert_nil row(reg, "never").approval
    text = R.render(roster(reg).rows)
    assert_match(/never .*approval: none/, text)
    assert_match(/stopped .*approval: #{Regexp.escape(stopped.approval.id)} in force/, text)
  end

  def test_a_cancelled_request_does_not_stand
    name = approve("stopped")
    approvals.answer_no!(name, started_by: "owner", terminal: true)
    assert_nil row(registry(["stopped", StoppedAdapter]), "stopped").approval
  end

  # -- order, render, json ----------------------------------------------------------

  def full_registry
    registry(["suspended", SuspendedAdapter], ["complete", CompleteAdapter], ["never", NeverAdapter],
             ["died", DiedAdapter], ["stopped", StoppedAdapter], ["running", RunningAdapter], ["plain", PlainAdapter])
  end

  def seed_all
    trickle("running", pid: LIVE_PID, log: "2026-12-06T09:00:00Z START running/running (pid 4242): held 1\n")
    trickle("stopped", log: "2026-12-01T10:00:00Z SUMMARY stopped: 1 slice(s), +0 held, held 1, remaining 1, " \
                            "1s — stop requested\n")
    trickle("died", pid: DEAD_PID, log: "2026-12-02T10:00:00Z SLICE died/died #1 [yield]: +2 held\n")
    last_slice("complete", "complete", at: "2026-12-03T10:00:00Z", classification: "cone_exhausted",
                                       held: [20, 20], remaining: [0, 0])
  end

  def test_rows_sort_live_then_stopped_and_died_then_never_run_then_complete_and_suspended
    seed_all
    assert_equal %w[running died stopped never complete suspended], roster(full_registry).rows.map(&:slug)
  end

  def test_render_prints_a_header_and_two_lines_per_source
    seed_all
    lines = R.render(roster(full_registry).rows).lines(chomp: true)
    assert_match(/\Apaced crawls: 6 declared — 1 running, 1 stopped, 1 died, 1 never run, 1 complete, 1 suspended\z/,
                 lines.first)
    assert_equal 13, lines.size
    assert_match(/\A  running +running \(pid 4242\) +held unknown, remaining unknown +approval: none\z/, lines[1])
    assert_match(/\A      stop: bundle exec rake "trickle:stop\[running\]" · last 2026-12-06 09:00 UTC: START/,
                 lines[2])
    assert_match(%r{\A      start: bin/nabu runs start crawl never · never run on this box}, lines[8])
    assert_match(/\A      no start: suspended by declaration: await upstream OCR serving — no start applies/, lines[12])
  end

  def test_json_rows_carry_stable_keys
    seed_all
    rows = roster(full_registry).rows.map(&:to_json_h)
    keys = %w[slug state pid reason held remaining counts_from lanes last_event last_event_at approval run_card log
              start_command stop_command no_start unloaded unloaded_exact last_load_at load_command index_state
              heal_command]
    rows.each { |hash| assert_equal keys, hash.keys }
    complete = rows.find { |hash| hash["slug"] == "complete" }
    assert_equal [{ "name" => "complete", "last_slice_at" => "2026-12-03T10:00:00Z",
                    "classification" => "cone_exhausted", "held" => 20, "added" => 0, "remaining" => 0 }],
                 complete["lanes"]
    assert_equal "2026-12-03T10:00:00Z", complete["last_event_at"]
    JSON.generate(rows) # serializable as is
  end

  # `rake trickle:status` prints the roster over the REAL registry: every
  # declared paced-crawl source, not only the ones with files in
  # local/trickle/ (one subprocess; a throwaway canonical/ and local/).
  def test_the_rake_task_prints_every_declared_paced_source
    project = File.expand_path("../..", __dir__)
    sources = File.join(project, "config", "sources")
    real = Nabu::SourceRegistry.load(sources)
    declared = real.each_source.select do |entry|
      entry.adapter_class.method_defined?(:paced_crawls)
    rescue Nabu::ValidationError
      false
    end
    # The stopped-state probe needs a source the roster can show as
    # stopped: one suspended by declaration reads "suspended" whatever
    # its trickle log says.
    stoppable = declared.find { |entry| Nabu::PacedCrawl.suspension(entry.adapter_class).nil? }.slug
    declared = declared.map(&:slug)
    refute_empty declared
    trickle(stoppable, log: "2026-12-01T10:00:00Z SUMMARY #{stoppable}: 1 slice(s), +0 held, held 1, " \
                            "remaining 1, 1s — stop requested\n")
    config = File.join(@root, "nabu.yml")
    File.write(config, YAML.dump("paths" => { "canonical" => @canonical, "db" => File.join(@root, "db"),
                                              "local" => @local, "sources" => sources }))

    out, err, status = Open3.capture3({ "NABU_CONFIG" => config }, RbConfig.ruby, "-S", "rake", "-f",
                                      File.join(project, "Rakefile"), "trickle:status", chdir: project)

    assert status.success?, err
    assert_match(/\Apaced crawls: #{declared.size} declared — /, out)
    declared.each { |slug| assert_match(/^  #{Regexp.escape(slug)} /, out, "#{slug} missing from the roster") }
    assert_match(/^  #{Regexp.escape(stoppable)} +stopped /, out)
    refute_path_exists File.join(@root, "db"), "the roster writes nothing"
  end

  def test_detail_renders_one_source_in_full
    seed_all
    text = R.detail(roster(full_registry).row("complete"))
    assert_match(/^state: +complete$/, text)
    assert_match(/^lane complete: +last slice 2026-12-03T10:00:00Z cone-exhausted, held 20, remaining 0$/, text)
    assert_match(/^no start: +the crawl ledger marks every lane's cone exhausted/, text)
    assert_nil roster(full_registry).row("plain")
  end

  # -- the index refreshes owed ------------------------------------------------

  # A pending slice marker of a registered source, and a deferred-index
  # source whose slice is behind its loaded text, are refreshes owed; an
  # unregistered marker and a current deferred source are not.
  def test_the_refresh_reader_names_pending_slices_and_deferred_sources_behind
    fulltext_path = File.join(@root, "fulltext.sqlite3")
    catalog_path = File.join(@root, "catalog.sqlite3")
    catalog = Nabu::Store.connect(catalog_path)
    Nabu::Store.migrate!(catalog)
    catalog.disconnect
    fulltext = Nabu::Store.connect_fulltext(fulltext_path)
    fulltext.run(Nabu::Store::Indexer::CREATE_TABLE)
    %w[pap gone].each { |slug| Nabu::Store::Indexer.mark_slice_pending!(fulltext, slug) }
    fulltext.disconnect
    behind = Nabu::SourceRegistry::Entry.new(slug: "slow", adapter_class_name: "TestAdapter", wired: true,
                                             sync_policy: "manual", index_policy: "deferred")
    current = Nabu::SourceRegistry::Entry.new(slug: "fresh", adapter_class_name: "TestAdapter", wired: true,
                                              sync_policy: "manual", index_policy: "deferred")
    reg = Nabu::SourceRegistry.new([entry("pap", NeverAdapter), behind, current])
    probe = Nabu::Store::Indexer.method(:slice_behind?)
    Nabu::Store::Indexer.define_singleton_method(:slice_behind?) { |_fulltext, _catalog, slug| slug == "slow" }

    reader = R.refresh_reader(fulltext_path: fulltext_path, catalog_path: catalog_path, registry: reg)
    assert_equal [%w[pap pending], %w[slow behind]], reader.call
    block = R.refresh_block(reader.call)
    assert_match(%r{^  pap +pending +bin/nabu runs start index pap$}, block)
    assert_match(%r{^  slow +behind +bin/nabu runs start index slow$}, block)
    assert_equal "", R.refresh_block([])
    assert_empty R.refresh_reader(fulltext_path: File.join(@root, "none"), catalog_path: catalog_path,
                                  registry: reg).call
  ensure
    Nabu::Store::Indexer.define_singleton_method(:slice_behind?, probe) if probe
  end
end
