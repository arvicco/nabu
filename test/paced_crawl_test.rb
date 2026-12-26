# frozen_string_literal: true

require "test_helper"
require "support/paced_crawl_conformance"
require "tmpdir"

# The paced-crawl engine (architecture §19), driven through the shared
# conformance suite by an in-memory fake lane, plus the engine-only pins:
# pacing and backoff through the injected sleeper/clock, look-ahead
# spacing, re-probe choice and accounting, spec/outcome validation, the
# ledger's on-disk shape.
class PacedCrawlTest < Minitest::Test
  include PacedCrawlConformance

  PC = Nabu::PacedCrawl

  def spec(slice: 3, delay: 0.0, backoff: 0.0, attempts: 3)
    PC::Spec.new(
      name: "items", ledger_file: ".items-crawl.json",
      classes: { denied: "denied", empty: "empty", timeout: "timeout-stuck" },
      delay: delay, slice: slice, timeout_attempts: attempts, timeout_backoff: backoff,
      schedule: PC::Schedule.new(cadence: :per_phase, slices_per_phase: 2, stop_after_zero_slices: 3)
    )
  end

  def stores = @stores ||= Hash.new { |hash, dir| hash[dir] = Set.new }

  # The fake lane: ids held in memory per dir; the script's symbols become
  # Outcomes the way a real lane's transport would answer.
  def fake_engine(dir:, ids:, script:, spec: self.spec, **)
    store = stores[dir]
    PC::Engine.new(
      spec: spec, dir: dir, universe: -> { ids }, held: ->(id) { store.include?(id) },
      fetch_one: lambda do |id|
        next pcd_fake_drop(id) if @pcd_dropped

        case script.call(id)
        when :ok then (store << id) && PC::Outcome.from_body(:ok, http_status: 200, body: '{"list":[1]}')
        when :denied then PC::Outcome.from_body(:denied, http_status: 403, body: PC_REFUSAL_BODY)
        when :empty then PC::Outcome.from_body(:empty, http_status: 200, body: '{"list":[]}')
        when :timeout then PC::Outcome.new(status: :timeout)
        when :halt then PC::Outcome.halt(reason: "quota floor", evidence: { http_status: 200, remaining: 3 })
        when :fatal then raise Nabu::FetchError, "transport error for #{id}: certificate verify failed"
        when :unserved then raise Nabu::FetchError, "HTTP 500 for #{id}"
        end
      end,
      **
    )
  end

  def paced_crawl_engine(dir:, ids:, slice:, script:)
    fake_engine(dir: dir, ids: ids, script: script, spec: spec(slice: slice))
  end

  def paced_crawl_hold!(dir, id) = stores[dir] << id

  # The dropped-wire law's transport for the fake lanes: the words a real
  # lane's transport error carries, read by the shared rule.
  def pcd_with_dropped_wire(error)
    @pcd_dropped = error
    yield
  ensure
    @pcd_dropped = nil
  end

  def pcd_fake_drop(id) = PC.timeout_outcome(Nabu::FetchError.new("transport error for #{id}: #{@pcd_dropped.message}"))

  # A clock the sleeper advances: elapsed is exactly the paced time.
  def fake_time
    now = [0.0]
    slept = []
    [slept, -> { now[0] }, lambda { |seconds|
      slept << seconds
      now[0] += seconds
    }]
  end

  # -- the periodic load a running crawl declares ---------------------------

  def test_a_schedule_declares_the_default_periodic_load_unless_it_names_its_own
    schedule = PC::Schedule.new(cadence: :per_phase, slices_per_phase: 2, stop_after_zero_slices: 3)
    assert_equal PC::DEFAULT_PERIODIC_LOAD, schedule.periodic_load
    assert_equal [500, 0.25, 6 * 3600], PC::DEFAULT_PERIODIC_LOAD.to_h.values_at(:min_payloads, :share, :min_interval)
    none = PC::Schedule.new(cadence: :per_phase, slices_per_phase: 2, stop_after_zero_slices: 3, periodic_load: nil)
    assert_nil none.periodic_load, "nil: the crawl loads at its end only"
    assert_raises(ArgumentError) { PC::LoadRule.new(min_payloads: 0, share: 0.25, min_interval: 60) }
    assert_raises(ArgumentError) { PC::LoadRule.new(min_payloads: 5, share: -1, min_interval: 60) }
    assert_raises(ArgumentError) { PC::LoadRule.new(min_payloads: 5, share: 0.25, min_interval: -1) }
  end

  Measure = Struct.new(:unloaded, :baseline, :last_load_at, keyword_init: true) do
    def positive? = unloaded.positive?
  end

  # Due at max(min_payloads, share × what the last load read) unloaded,
  # and min_interval after the last load began and after the run's own
  # last try.
  # A class's constants can include autoload stubs (Ruby 3.3's Object
  # carries one for SortedSet that raises when touched). Reading a
  # declaration must never load one.
  def test_schedules_of_never_triggers_an_autoload
    holder = Class.new
    holder.autoload(:NeverLoaded, "/nonexistent/nabu-never-loaded")

    assert_empty Nabu::PacedCrawl.schedules_of(holder)
    assert_nil Nabu::PacedCrawl.suspension(holder)
    assert holder.autoload?(:NeverLoaded), "the stub is left untouched"
  end

  def test_the_load_rule_is_due_past_its_threshold_and_its_interval
    rule = PC::LoadRule.new(min_payloads: 500, share: 0.25, min_interval: 3600)
    now = Time.utc(2026, 12, 8, 12)
    long_ago = now - 7200
    assert_equal 500, rule.threshold(100)
    assert_equal 5_550, rule.threshold(22_200)
    assert rule.due?(Measure.new(unloaded: 500, baseline: 100, last_load_at: long_ago), now: now)
    refute rule.due?(Measure.new(unloaded: 499, baseline: 100, last_load_at: long_ago), now: now)
    refute rule.due?(Measure.new(unloaded: 5_000, baseline: 22_200, last_load_at: long_ago), now: now),
           "a big source waits for a quarter of what its last load read"
    assert rule.due?(Measure.new(unloaded: 600, baseline: 0, last_load_at: nil), now: now), "never loaded"
    refute rule.due?(Measure.new(unloaded: 600, baseline: 0, last_load_at: now - 60), now: now)
    refute rule.due?(Measure.new(unloaded: 600, baseline: 0, last_load_at: long_ago), now: now, last_try: now - 60)
    refute rule.due?(nil, now: now)
  end

  def test_requests_are_paced_by_the_delay_and_elapsed_reads_the_clock
    slept, clock, sleeper = fake_time
    Dir.mktmpdir do |dir|
      _, script = pc_upstream
      engine = fake_engine(dir: dir, ids: PC_IDS, script: script, spec: spec(delay: 1.0),
                           clock: clock, sleeper: sleeper)
      report = engine.slice!
      assert_equal [1.0, 1.0], slept, "a delay between every two requests, none before the first"
      assert_in_delta 2.0, report.elapsed
      assert_in_delta 2.0 / 3, report.pace
      assert_match(%r{3 request\(s\) in 2\.0s \(0\.67 s/request\)}, report.lines.last)
      engine.slice!
      assert_equal [1.0] * 5, slept, "the pacing holds across slices of one engine"
    end
  end

  def test_a_timeout_backs_off_doubling_between_attempts
    slept, clock, sleeper = fake_time
    Dir.mktmpdir do |dir|
      _, script = pc_upstream({ "101" => :timeout })
      lines = []
      engine = fake_engine(dir: dir, ids: PC_IDS, script: script, spec: spec(slice: 2, delay: 1.0, backoff: 5.0),
                           clock: clock, sleeper: sleeper, progress: ->(line) { lines << line })
      report = engine.slice!
      assert_equal [5.0, 1.0, 10.0, 1.0, 1.0], slept, "backoff 5 s then 10 s, each request still paced"
      assert_equal ["101"], report.stuck
      assert_equal 4, report.requests
      assert_includes lines, "items: 101 timed out 3× — ledgered timeout-stuck, moving on\n"
    end
  end

  def test_look_ahead_probes_are_exponentially_spaced_and_at_most_six
    Dir.mktmpdir do |dir|
      ids = (1000..1199).map(&:to_s)
      asked, script = pc_upstream({}, default: :denied)
      report = fake_engine(dir: dir, ids: ids, script: script, spec: spec(slice: 2)).slice!
      assert_equal :all_refused, report.classification
      assert_equal([2, 4, 8, 16, 32, 64], report.lookahead.map { |probe| probe[:ahead] })
      assert_equal %w[1003 1005 1009 1017 1033 1065], report.lookahead.map { |probe| probe[:id] },
                   "the id that many past the new frontier (1002)"
      assert_nil report.breakout
      assert_nil report.reprobe, "nothing held — no re-probe, the refusals stay per-id"
      assert_equal 2 + 6, asked.size
      assert_match(/no servable text within 64 id\(s\) probed/, report.lines.join("\n"))
    end
  end

  def test_the_reprobe_takes_the_held_id_nearest_before_the_frontier
    Dir.mktmpdir do |dir|
      %w[101 103 105].each { |id| stores[dir] << id }
      ledger = { "denied" => %w[102 104], "empty" => [], "timeout-stuck" => [] }
      File.write(File.join(dir, ".items-crawl.json"), JSON.generate(ledger))
      asked, script = pc_upstream({}, default: :denied)
      report = fake_engine(dir: dir, ids: PC_IDS, script: script, spec: spec(slice: 1)).slice!
      assert_equal "106", report.frontier[:before]
      assert_equal "105", report.reprobe[:id]
      assert_equal %w[106 105], asked, "the slice's one ask, then the one re-probe — refused, so no look-ahead"
      assert_equal :upstream_refusing, report.classification
    end
  end

  def test_the_breakout_estimate_costs_the_distance_at_the_current_pace
    _, clock, sleeper = fake_time
    Dir.mktmpdir do |dir|
      ids = (1000..1019).map(&:to_s)
      answers = (1000..1004).to_h { |n| [n.to_s, :denied] }
      _, script = pc_upstream(answers)
      report = fake_engine(dir: dir, ids: ids, script: script, spec: spec(slice: 2, delay: 1.0),
                           clock: clock, sleeper: sleeper).slice!
      assert_equal([[2, :denied], [4, :ok], [8, :ok], [16, :ok], [18, :ok]],
                   report.lookahead.map { |probe| probe.values_at(:ahead, :status) })
      assert_equal 4, report.breakout[:ahead]
      assert_match(/servable text answers 4 id\(s\) past the frontier \(~2 slice\(s\), ~3\.4s at the current pace\)/,
                   report.lines.join("\n"))
    end
  end

  def test_progress_reports_every_fifty_asks
    Dir.mktmpdir do |dir|
      lines = []
      _, script = pc_upstream({ "1119" => :ok }, default: :denied) # the held id's re-probe answers
      ids = (1000..1120).map(&:to_s)
      stores[dir] << "1119"
      fake_engine(dir: dir, ids: ids, script: script, spec: spec(slice: 100), progress: ->(line) { lines << line })
        .slice!
      assert_equal ["items: +0 ok, 50 refused (50/100)…\n", "items: +0 ok, 100 refused (100/100)…\n"], lines
    end
  end

  def test_the_ledger_on_disk_keeps_the_class_arrays_and_adds_last_slice
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, ".items-crawl.json"), JSON.generate({ "denied" => %w[112 101], "legacy" => 1 }))
      _, script = pc_upstream({ "102" => :empty })
      engine = fake_engine(dir: dir, ids: PC_IDS, script: script, spec: spec(slice: 2))
      assert_equal({ "denied" => %w[101 112], "empty" => [], "timeout-stuck" => [] }, engine.ledger,
                   "a ledger from before a class existed reads that class empty")
      engine.slice!
      on_disk = JSON.parse(File.read(engine.ledger_path))
      assert_equal %w[denied empty timeout-stuck last_slice], on_disk.keys
      assert_equal [%w[101 112], ["102"], []], on_disk.values_at("denied", "empty", "timeout-stuck")
      assert_equal "items", on_disk.dig("last_slice", "name")
      refute File.exist?("#{engine.ledger_path}.tmp"), "written through a staging name and renamed"
      assert_equal on_disk["last_slice"], engine.last_slice
    end
  end

  def test_the_default_codec_is_flat_and_passes_foreign_sections_through
    assert_same PC::FLAT_CODEC, spec.codec
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, ".items-crawl.json"),
                 JSON.generate({ "denied" => %w[112], "pages" => { "7" => %w[a b] }, "server-error" => %w[9],
                                 "legacy" => 1, "last_slice" => { "name" => "old" } }))
      _, script = pc_upstream({ "101" => :denied })
      engine = fake_engine(dir: dir, ids: PC_IDS, script: script, spec: spec(slice: 1))
      assert_equal({ "name" => "old" }, engine.last_slice)
      engine.slice!
      on_disk = JSON.parse(File.read(engine.ledger_path))
      assert_equal %w[denied empty timeout-stuck pages server-error last_slice], on_disk.keys,
                   "classes first, then the foreign sections, then the engine's last_slice"
      assert_equal [%w[101 112], { "7" => %w[a b] }, %w[9]], on_disk.values_at("denied", "pages", "server-error")
      assert_equal "items", on_disk.dig("last_slice", "name")
    end
  end

  # A nested on-disk shape: the classes live under one "refused" map.
  class NestedCodec
    def load(raw) = raw.fetch("refused", {}).transform_values { |ids| ids.to_set(&:to_s) }

    def dump(classes, raw)
      raw.merge("refused" => classes.transform_values { |ids| ids.to_a.sort })
    end
  end

  def test_a_lane_codec_routes_every_ledger_read_and_write
    lane = spec(slice: 2).with(codec: NestedCodec.new)
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, ".items-crawl.json"),
                 JSON.generate({ "refused" => { "denied" => %w[101] }, "pages" => { "1" => [2] } }))
      asked, script = pc_upstream({ "103" => :empty })
      engine = fake_engine(dir: dir, ids: PC_IDS, script: script, spec: lane)
      assert_equal %w[101], engine.ledger.fetch("denied")
      engine.slice!
      assert_equal %w[102 103], asked, "the codec's ledgered id is never asked"
      on_disk = JSON.parse(File.read(engine.ledger_path))
      assert_equal %w[refused pages last_slice], on_disk.keys
      assert_equal({ "denied" => %w[101], "empty" => %w[103], "timeout-stuck" => [] }, on_disk["refused"])
      assert_equal({ "1" => [2] }, on_disk["pages"])
    end
  end

  # ── releases: ledgered ids handed back to the crawl ──

  # A slice that ledgered 101–103 "empty" and held the rest: the cone's end.
  def exhausted_lane(dir, spec: self.spec(slice: 20), **)
    _, script = pc_upstream({ "101" => :empty, "102" => :empty, "103" => :empty })
    engine = fake_engine(dir: dir, ids: PC_IDS, script: script, spec: spec, **)
    engine.slice!
    assert_equal "cone_exhausted", engine.slice!.classification.to_s
    engine
  end

  def test_a_release_hands_ledgered_ids_back_to_the_crawl_in_cone_order
    Dir.mktmpdir do |dir|
      exhausted_lane(dir)
      path = File.join(dir, ".items-crawl.json")
      File.write(path, JSON.generate(JSON.parse(File.read(path)).merge("pages" => { "1" => [2] })))
      asked, script = pc_upstream
      engine = fake_engine(dir: dir, ids: PC_IDS, script: script, spec: spec(slice: 20))
      offered = []
      released = engine.release!("empty") do |id|
        offered << id
        id != "102"
      end
      assert_equal %w[101 103], released
      assert_equal %w[101 102 103], offered, "the block sees the class's ids, sorted"
      on_disk = JSON.parse(File.read(engine.ledger_path))
      assert_equal ["102"], on_disk["empty"]
      assert_equal({ "1" => [2] }, on_disk["pages"], "a foreign section passes through")
      assert_equal "items", on_disk.dig("last_slice", "name"), "the last slice is kept"
      refute File.exist?("#{engine.ledger_path}.tmp"), "written through a staging name and renamed"
      assert_empty engine.release!("empty") { |_id| false }, "nothing selected, nothing released"

      report = engine.slice!
      assert_equal %w[101 103], asked, "the released ids are asked again, in cone order"
      assert_equal 2, report.ok
    end
  end

  # The span a past slice's frontier crossed, read off the universe and the
  # ledger alone (the block review's measure — no held?, no request).
  def test_the_ledgered_span_reads_a_frontier_range_in_cone_order
    Dir.mktmpdir do |dir|
      ledger = { "denied" => %w[106 103], "empty" => %w[104], "timeout-stuck" => %w[110] }
      File.write(File.join(dir, ".items-crawl.json"), JSON.generate(ledger))
      engine = PC::Engine.new(spec: spec, dir: dir, universe: -> { PC_IDS },
                              held: ->(_) { raise "the span never asks held?" },
                              fetch_one: ->(_) { raise "the span never asks upstream" })
      assert_equal({ "denied" => %w[103 106], "empty" => %w[104] }, engine.ledgered_span("103", "107"))
      assert_equal({ "timeout-stuck" => %w[110] }, engine.ledgered_span("107", nil), "nil: to the cone's end")
      assert_nil engine.ledgered_span("999", nil), "a frontier id outside the census resolves no span"
      assert_nil engine.ledgered_span("103", "999")
    end
  end

  def test_a_release_names_a_declared_class
    Dir.mktmpdir do |dir|
      engine = fake_engine(dir: dir, ids: PC_IDS, script: ->(_id) { :ok })
      error = assert_raises(ArgumentError) { engine.release!("nope") { true } }
      assert_match(/no ledger class "nope"/, error.message)
    end
  end

  # The marker: a release that ran is recorded in the same ledger file, so a
  # one-time rule never runs twice (an id truly empty upstream is ledgered
  # again by the next slice and stays ledgered).
  def test_a_marked_release_runs_once_and_its_marker_survives_every_write
    Dir.mktmpdir do |dir|
      exhausted_lane(dir)
      # the released three answer empty again; the held ids still serve
      # (the re-probe answers — not a block)
      script = ->(id) { %w[101 102 103].include?(id) ? :empty : :ok }
      engine = fake_engine(dir: dir, ids: PC_IDS, script: script, spec: spec(slice: 20),
                           now: -> { Time.utc(2026, 12, 13) })
      refute engine.released?("rule-1")
      assert_equal %w[101 102 103], engine.release!("empty", marker: "rule-1") { true }
      assert engine.released?("rule-1")
      engine.slice! # the three answer empty again: ledgered again
      assert_equal %w[101 102 103], engine.ledger.fetch("empty")
      on_disk = JSON.parse(File.read(engine.ledger_path))
      assert_equal({ "rule-1" => { "at" => "2026-12-13T00:00:00Z", "class" => "empty", "released" => 3 } },
                   on_disk["released"])
      assert_equal %w[denied empty timeout-stuck released last_slice], on_disk.keys

      again = fake_engine(dir: dir, ids: PC_IDS, script: ->(_id) { :empty }, spec: spec(slice: 20))
      called = false
      assert_empty(again.release!("empty", marker: "rule-1") { called = true })
      refute called, "a recorded release never selects again"
      assert_equal %w[101 102 103], again.ledger.fetch("empty")
    end
  end

  def test_the_marker_rides_beside_a_lane_codec
    lane = spec(slice: 20).with(codec: NestedCodec.new)
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, ".items-crawl.json"), JSON.generate({ "refused" => { "empty" => %w[101 102] } }))
      engine = fake_engine(dir: dir, ids: PC_IDS, script: ->(_id) { :ok }, spec: lane)
      assert_equal %w[101], engine.release!("empty", marker: "m") { |id| id == "101" }
      on_disk = JSON.parse(File.read(engine.ledger_path))
      assert_equal %w[102], on_disk.dig("refused", "empty")
      assert on_disk.dig("released", "m"), "the engine owns the marker section, whatever the codec"
      engine.slice!
      assert fake_engine(dir: dir, ids: PC_IDS, script: ->(_id) { :ok }, spec: lane).released?("m")
    end
  end

  # A release reopens a cone the last slice recorded as exhausted: the
  # persisted report is outdated in place (the crawl's readers — the run
  # roster, the rail plan — read it, never the universe).
  def test_a_release_reopens_the_cone_the_last_slice_recorded_exhausted
    Dir.mktmpdir do |dir|
      engine = exhausted_lane(dir)
      assert PC.cone_done?(engine.last_slice)
      engine.release!("empty", marker: "m") { true }
      slice = engine.last_slice
      refute PC.cone_done?(slice), "a released id is selectable again"
      assert_equal({ "release" => "m", "class" => "empty", "released" => 3 }, slice["reopened"].except("at"))
      assert_equal 3, slice.dig("remaining", "after")
      assert_equal 0, slice.dig("ledgered", "empty", "after")
      assert_equal 9, slice.dig("held", "after")
      assert_equal slice, JSON.parse(File.read(engine.ledger_path))["last_slice"]
      engine.slice!
      assert PC.cone_done?(engine.last_slice), "the next slice's report replaces the reopened one"
      refute engine.last_slice.key?("reopened")
    end
  end

  def test_cone_done_reads_the_cone_end_off_a_persisted_report
    refute PC.cone_done?(nil)
    assert PC.cone_done?({ "classification" => "cone_exhausted", "census" => 4 })
    assert PC.cone_done?({ "classification" => "yield", "census" => 4, "remaining" => { "after" => 0 } })
    refute PC.cone_done?({ "classification" => "cone_exhausted", "census" => 0 }), "an empty census is no cone"
    refute PC.cone_done?({ "classification" => "yield", "census" => 4, "remaining" => { "after" => 2 } })
    refute PC.cone_done?({ "classification" => "cone_exhausted", "census" => 4, "reopened" => {} })
  end

  # A lane DECLARES its one-time releases; every slice applies the pending
  # ones first, so a sync and a running crawl behave the same — and
  # building the engine (the status readers do) writes nothing.
  def test_a_declared_release_applies_before_the_next_slice_once
    rule = PC::Release.new(name: "rule-1", ledger_class: "empty", select: ->(id) { id != "102" },
                           note: "re-asking %<count>d id(s) ledgered empty under the old rule")
    Dir.mktmpdir do |dir|
      exhausted_lane(dir)
      before = File.read(File.join(dir, ".items-crawl.json"))
      lines = []
      asked, script = pc_upstream
      engine = fake_engine(dir: dir, ids: PC_IDS, script: script, spec: spec(slice: 20), releases: [rule],
                           progress: ->(line) { lines << line })
      assert_equal({ "rule-1" => %w[101 103] }, engine.pending_releases)
      engine.diagnose
      assert_equal before, File.read(engine.ledger_path), "reading the lane writes nothing"

      report = engine.slice!
      assert_equal %w[101 103], asked
      assert_equal 2, report.ok
      assert_equal ["items: re-asking 2 id(s) ledgered empty under the old rule (release rule-1)\n"],
                   lines.grep(/re-asking/)
      assert_empty engine.pending_releases

      lines.clear
      engine.slice!
      assert_empty lines.grep(/re-asking/), "a second run releases nothing and says nothing"
      assert_equal %w[101 103], asked
    end
  end

  def test_a_declared_release_that_selects_nothing_is_still_marked_and_silent
    rule = PC::Release.new(name: "rule-1", ledger_class: "empty", select: ->(_id) { false }, note: "%<count>d")
    Dir.mktmpdir do |dir|
      lines = []
      engine = fake_engine(dir: dir, ids: PC_IDS, script: ->(_id) { :ok }, releases: [rule],
                           progress: ->(line) { lines << line })
      engine.slice!
      assert engine.released?("rule-1")
      assert_empty lines.grep(/release/)
    end
  end

  def test_a_release_rule_validates_its_shape
    assert_raises(ArgumentError) { PC::Release.new(name: " ", ledger_class: "empty", select: ->(_id) {}, note: "x") }
    assert_raises(ArgumentError) { PC::Release.new(name: "a", ledger_class: "empty", select: nil, note: "x") }
    Dir.mktmpdir do |dir|
      rule = PC::Release.new(name: "a", ledger_class: "nope", select: ->(_id) { true }, note: "x")
      assert_raises(ArgumentError) { fake_engine(dir: dir, ids: PC_IDS, script: ->(_id) { :ok }, releases: [rule]) }
    end
  end

  # ── the clean stop ──

  def test_a_halt_ends_the_slice_cleanly_and_leaves_the_id_selectable
    Dir.mktmpdir do |dir|
      asked, script = pc_upstream({ "102" => :denied, "103" => :halt })
      report = fake_engine(dir: dir, ids: PC_IDS, script: script, spec: spec(slice: 10)).slice!
      assert_equal %w[101 102 103], asked, "nothing is asked after the halt — no further id, no probe"
      assert_equal :clean_stop, report.classification
      assert_predicate report, :halted?
      assert_equal({ id: "103", reason: "quota floor", evidence: { http_status: 200, remaining: 3 } }, report.halt)
      assert_equal [2, 1, 3], [report.attempted, report.ok, report.requests], "the halted id is not an answer"
      assert_equal({ "denied" => 1, "empty" => 0, "timeout-stuck" => 0 }, report.refused, "a halt is never refused")
      assert_nil report.reprobe
      assert_empty report.lookahead
      assert_equal "103", report.frontier[:after], "the halted id stays the frontier"
      assert_match(/CLEAN STOP at 103: quota floor \(http_status 200, remaining 3\)/, report.lines.first)

      resumed_asked, resumed_script = pc_upstream
      engine = fake_engine(dir: dir, ids: PC_IDS, script: resumed_script, spec: spec(slice: 1))
      assert(engine.ledger.values.none? { |ids| ids.include?("103") }, "a halt is never ledgered")
      engine.slice!
      assert_equal %w[103], resumed_asked, "the next slice re-asks the halted id first"
    end
  end

  def test_a_halt_on_the_first_id_is_a_clean_stop_not_a_zero_yield_pathology
    Dir.mktmpdir do |dir|
      stores[dir] << "112"
      _, script = pc_upstream({ "101" => :halt })
      report = fake_engine(dir: dir, ids: PC_IDS, script: script).slice!
      assert_equal :clean_stop, report.classification, "neither SelectionEmpty nor FrozenFrontier fires"
      assert_predicate report, :zero_yield?
      assert_nil report.reprobe, "a halt is not a refusal — no re-probe"
      text = report.lines.join("\n")
      refute_match(/ZERO-YIELD/, text)
      assert_match(/CLEAN STOP at 101/, text)
      on_disk = JSON.parse(File.read(File.join(dir, ".items-crawl.json")))
      assert_equal "clean_stop", on_disk.dig("last_slice", "classification")
    end
  end

  def test_a_halt_answered_to_a_probe_stops_the_probing_cleanly
    Dir.mktmpdir do |dir|
      stores[dir] << "101"
      asked, script = pc_upstream({ "101" => :halt }, default: :denied)
      report = fake_engine(dir: dir, ids: PC_IDS, script: script, spec: spec(slice: 2)).slice!
      assert_equal %w[102 103 101], asked
      assert_equal :clean_stop, report.classification, "a halted re-probe is a stop, not a wholesale block"
      assert_equal "101", report.halt[:id]
      assert_empty report.lookahead

      Dir.mktmpdir do |other|
        asked, script = pc_upstream({ "110" => :halt }, default: :denied)
        report = fake_engine(dir: other, ids: PC_IDS, script: script, spec: spec(slice: 2)).slice!
        assert_equal %w[101 102 104 106 110], asked, "the look-ahead stops at the halted probe"
        assert_equal :clean_stop, report.classification
        assert_equal([2, 4], report.lookahead.map { |probe| probe[:ahead] })
        assert_equal "110", report.halt[:id]
      end
    end
  end

  def test_a_halt_outcome_validates_its_shape
    halt = PC::Outcome.halt(reason: "429 Too Many Requests", evidence: { http_status: 429, retry_after: "60" })
    assert_equal :halt, halt.status
    assert_equal "429 Too Many Requests", halt.reason
    assert_equal({ http_status: 429, retry_after: "60" }, halt.evidence, "halt evidence is kept verbatim")
    assert_equal 429, halt.http_status
    refute_predicate halt, :ok?
    assert_predicate halt, :halt?
    assert_raises(ArgumentError) { PC::Outcome.new(status: :halt) }
    assert_raises(ArgumentError) { PC::Outcome.halt(reason: "") }
    assert_raises(ArgumentError) { PC::Outcome.new(status: :denied, reason: "x") }
    assert_raises(ArgumentError) { PC::Outcome.new(status: :halt, reason: "x", ledger_class: "denied") }
    assert_raises(ArgumentError) do
      PC::Spec.new(name: "x", ledger_file: ".x", classes: { halt: "h" }, delay: 0, slice: 1, schedule: nil)
    end
  end

  # ── the outage breaker ──

  def outage_spec(slice: 10, run: 3)
    spec(slice: slice, attempts: 1).with(outage_statuses: [:timeout], outage_run: run)
  end

  def ledger_now(dir, ids: PC_IDS)
    fake_engine(dir: dir, ids: ids, script: ->(_id) { flunk "no ask" }, spec: outage_spec).ledger
  end

  def test_staged_outage_failures_commit_when_a_later_id_answers
    Dir.mktmpdir do |dir|
      seen_at_recovery = nil
      asked, upstream = pc_upstream({ "101" => :timeout, "102" => :timeout, "104" => :timeout, "105" => :empty })
      script = lambda do |id|
        seen_at_recovery = ledger_now(dir) if id == "103"
        upstream.call(id)
      end
      report = fake_engine(dir: dir, ids: PC_IDS, script: script, spec: outage_spec(slice: 5)).slice!
      assert_equal %w[101 102 103 104 105], asked
      assert_empty seen_at_recovery["timeout-stuck"], "staged failures are not on disk before upstream answers"
      assert_equal({ "denied" => [], "empty" => %w[105], "timeout-stuck" => %w[101 102 104] }, ledger_now(dir),
                   "an ok and a non-outage refusal each commit the run before them")
      assert_equal %w[101 102 104], report.stuck
      assert_equal 3, report.refused["timeout-stuck"]
      assert_equal :yield, report.classification
      assert_nil report.outage
    end
  end

  def test_an_outage_run_aborts_the_slice_and_drops_the_run_unledgered
    Dir.mktmpdir do |dir|
      stores[dir] << "112"
      asked, script = pc_upstream({ "101" => :denied, "102" => :timeout, "103" => :timeout, "104" => :timeout })
      report = fake_engine(dir: dir, ids: PC_IDS, script: script, spec: outage_spec).slice!
      assert_equal %w[101 102 103 104], asked, "the third consecutive failure ends the slice — no probe after"
      assert_equal :outage_abort, report.classification
      assert_predicate report, :outage_aborted?
      assert_equal({ aborted: true, count: 3, ids: %w[102 103 104] }, report.outage.slice(:aborted, :count, :ids))
      assert_equal %w[104 timeout], report.outage[:last].values_at(:id, :status).map(&:to_s)
      assert_equal({ "denied" => %w[101], "empty" => [], "timeout-stuck" => [] }, ledger_now(dir),
                   "everything before the run stays; nothing from the run is ledgered")
      assert_equal({ "denied" => 1, "empty" => 0, "timeout-stuck" => 0 }, report.refused)
      assert_empty report.stuck
      assert_nil report.reprobe
      assert_empty report.lookahead
      assert_equal "102", report.frontier[:after]
      text = report.lines.join("\n")
      refute_match(/ZERO-YIELD/, text)
      assert_match(/OUTAGE ABORT: 3 consecutive outage answer\(s\) \(timeout\) at 102…104 — .*last: 104 timeout/,
                   text)

      resumed, resumed_script = pc_upstream
      fake_engine(dir: dir, ids: PC_IDS, script: resumed_script, spec: outage_spec(slice: 1)).slice!
      assert_equal %w[102], resumed, "the dropped run is re-asked next slice"
    end
  end

  def test_a_run_still_staged_when_the_slice_ends_stays_unledgered
    Dir.mktmpdir do |dir|
      _, script = pc_upstream({ "102" => :timeout })
      report = fake_engine(dir: dir, ids: PC_IDS, script: script, spec: outage_spec(slice: 2)).slice!
      assert_equal :yield, report.classification, "no FrozenFrontier for the staged id"
      assert_equal({ aborted: false, count: 1, ids: %w[102] }, report.outage.slice(:aborted, :count, :ids))
      refute_predicate report, :outage_aborted?
      assert_empty ledger_now(dir)["timeout-stuck"]
      assert_match(/OUTAGE STAGE: 1 outage answer\(s\) \(timeout\) at 102 uncommitted/, report.lines.join("\n"))
    end
  end

  def test_a_slice_killed_mid_stage_loses_only_the_staged_items
    Dir.mktmpdir do |dir|
      _, script = pc_upstream({ "101" => :denied, "102" => :timeout, "103" => :fatal })
      assert_raises(Nabu::FetchError) { fake_engine(dir: dir, ids: PC_IDS, script: script, spec: outage_spec).slice! }
      assert_equal({ "denied" => %w[101], "empty" => [], "timeout-stuck" => [] }, ledger_now(dir))
    end
  end

  def test_a_lane_declares_the_time_one_answer_takes_beside_its_delay
    assert_in_delta 0.0, spec.answer_seconds, 0.0001, "an item answers at once unless declared"
    slow = spec(delay: 10.0).with(answer_seconds: 190)
    assert_in_delta 190.0, slow.answer_seconds, 0.0001
    assert_in_delta 200.0, slow.item_seconds, 0.0001, "a read never sliced costs delay + answer per item"
    assert_raises(ArgumentError) { spec.with(answer_seconds: -1) }
    assert_raises(ArgumentError) { spec.with(answer_seconds: "slow") }
  end

  def test_the_outage_knobs_validate
    assert_equal [[], nil], spec.to_h.values_at(:outage_statuses, :outage_run), "off by default"
    assert_equal [[:timeout], 3], outage_spec.to_h.values_at(:outage_statuses, :outage_run)
    assert_raises(ArgumentError) { spec.with(outage_statuses: [:ok], outage_run: 2) }
    assert_raises(ArgumentError) { spec.with(outage_statuses: [:halt], outage_run: 2) }
    assert_raises(ArgumentError) { spec.with(outage_statuses: [:timeout]) }
    assert_raises(ArgumentError) { spec.with(outage_run: 3) }
    assert_raises(ArgumentError) { spec.with(outage_statuses: [:timeout], outage_run: 0) }
    assert_raises(ArgumentError) do
      PC::Spec.new(name: "x", ledger_file: ".x", classes: { denied: "denied" }, delay: 0, slice: 1, schedule: nil,
                   outage_statuses: [:timeout], outage_run: 2)
    end
  end

  def test_an_undeclared_terminal_answer_raises
    lane = PC::Spec.new(name: "x", ledger_file: ".x.json", classes: { denied: "denied" }, delay: 0, slice: 1,
                        schedule: nil)
    Dir.mktmpdir do |dir|
      engine = PC::Engine.new(spec: lane, dir: dir, universe: -> { %w[1] }, held: ->(_id) { false },
                              fetch_one: ->(_id) { PC::Outcome.new(status: :empty) })
      assert_raises(PC::Error) { engine.slice! }
    end
  end

  # A lane whose upstream answers several refusals of one terminal kind
  # (a 404 "no text" beside a 403) ledgers each under its own declared
  # class: the Outcome names it, the Spec declares it per status.
  def subclass_spec
    PC::Spec.new(
      name: "zips", ledger_file: ".zips-crawl.json",
      classes: { denied: "denied", empty: "empty", timeout: "timeout-stuck" },
      subclasses: { denied: ["missing"], empty: ["malformed"] },
      delay: 0, slice: 4, schedule: PC::Schedule.new(cadence: :per_phase, slices_per_phase: 1,
                                                     stop_after_zero_slices: 1)
    )
  end

  def test_a_lane_ledgers_declared_subclasses_of_a_terminal_answer
    assert_equal %w[denied missing empty malformed timeout-stuck], subclass_spec.class_names,
                 "each status's class, then its subclasses, in declaration order"
    answers = {
      "1" => PC::Outcome.new(status: :denied, ledger_class: "missing"),
      "2" => PC::Outcome.new(status: :denied),
      "3" => PC::Outcome.new(status: :empty, ledger_class: "malformed")
    }
    Dir.mktmpdir do |dir|
      engine = PC::Engine.new(spec: subclass_spec, dir: dir, universe: -> { %w[1 2 3] }, held: ->(_id) { false },
                              fetch_one: ->(id) { answers.fetch(id) })
      report = engine.slice!
      assert_equal({ "denied" => ["2"], "missing" => ["1"], "empty" => [], "malformed" => ["3"],
                     "timeout-stuck" => [] }, engine.ledger)
      assert_equal({ "denied" => 1, "missing" => 1, "empty" => 0, "malformed" => 1, "timeout-stuck" => 0 },
                   report.refused)
      assert_match(/ledgered 3 \(\+3\) \[denied 1, missing 1, empty 0, malformed 1, timeout-stuck 0\]/,
                   report.lines.join("\n"))
    end
  end

  def test_an_outcome_naming_a_class_its_status_does_not_declare_raises
    Dir.mktmpdir do |dir|
      engine = PC::Engine.new(spec: subclass_spec, dir: dir, universe: -> { %w[1] }, held: ->(_id) { false },
                              fetch_one: ->(_id) { PC::Outcome.new(status: :denied, ledger_class: "malformed") })
      error = assert_raises(PC::Error) { engine.slice! }
      assert_match(/malformed/, error.message)
    end
    assert_raises(ArgumentError) { PC::Outcome.new(status: :ok, ledger_class: "missing") }
    assert_raises(ArgumentError) do
      PC::Spec.new(name: "x", ledger_file: ".x", classes: { denied: "denied" }, subclasses: { empty: ["e"] },
                   delay: 0, slice: 1, schedule: nil)
    end
  end

  def test_fetch_one_must_answer_an_outcome
    Dir.mktmpdir do |dir|
      engine = PC::Engine.new(spec: spec, dir: dir, universe: -> { %w[1] }, held: ->(_id) { false },
                              fetch_one: ->(_id) { :ok })
      assert_raises(PC::Error) { engine.slice! }
    end
  end

  def test_spec_and_outcome_validate_their_shape
    assert_raises(ArgumentError) { spec(slice: 0) }
    assert_raises(ArgumentError) { spec(attempts: 0) }
    assert_raises(ArgumentError) do
      PC::Spec.new(name: "x", ledger_file: ".x", classes: { ok: "ok" }, delay: 0, slice: 1, schedule: nil)
    end
    assert_raises(ArgumentError) { PC::Outcome.new(status: :maybe) }
    assert_equal "books", spec.with(name: "books").name, "a lane retunes through #with"
    outcome = PC::Outcome.from_body(:denied, http_status: 403, body: "This  PID\nis not allowed#{'x' * 200}")
    assert_equal 403, outcome.http_status
    assert_operator outcome.body_head.bytesize, :<=, PC::BODY_HEAD_BYTES
    assert outcome.body_head.start_with?("This PID is not allowed"), "whitespace collapsed"
    assert_equal "ab", PC.body_head("ab\xE3\x81".b), "a byte cut mid-character is scrubbed, never raised on"
  end

  # ── THE UNSERVED RULE, engine-only pins ──

  def raising_engine(dir, errors, slice: 12)
    store = stores[dir]
    asked = []
    engine = PC::Engine.new(
      spec: spec(slice: slice), dir: dir, universe: -> { PC_IDS }, held: ->(id) { store.include?(id) },
      sleeper: ->(_) {},
      fetch_one: lambda do |id|
        asked << id
        raise errors[id] if errors.key?(id)

        (store << id) && PC::Outcome.from_body(:ok, http_status: 200, body: "{}")
      end
    )
    [engine, asked]
  end

  def test_redirect_follows_own_words_name_the_status
    stubs = Faraday::Adapter::Test::Stubs.new { |stub| stub.get("/x") { [502, {}, "Bad Gateway"] } }
    http = Faraday.new { |builder| builder.adapter(:test, stubs) }
    error = assert_raises(Nabu::FetchError) do
      Nabu::RedirectFollow.get("https://example.org/x", http: http, error: Nabu::FetchError)
    end
    assert_equal 502, PC.unservable_status(error)
    assert_equal 404, PC.unservable_status(Nabu::FetchError.new("lane: HTTP 404 for https://e.org/a"))
    assert_nil PC.unservable_status(Nabu::FetchError.new("HTTP 403 for https://e.org/a")), "a refusal stops"
    assert_nil PC.unservable_status(Nabu::FetchError.new("HTTP 429 for https://e.org/a")), "a rate limit stops"
    assert_nil PC.unservable_status(Nabu::FetchError.new("transport error for https://e.org/a: reset"))
    assert_nil PC.unservable_status(Nabu::Error.new("HTTP 500 for https://e.org/a")), "a fetch error only"
  end

  def test_a_404_or_an_unparsable_body_on_one_id_is_recorded_and_the_read_goes_on
    Dir.mktmpdir do |dir|
      errors = { "102" => Nabu::FetchError.new("HTTP 404 for https://e.org/102"),
                 "105" => Nabu::ParseError.new("record 105: unexpected token at '\"Alegor'") }
      engine, asked = raising_engine(dir, errors)
      report = engine.slice!
      assert_equal 10, report.ok
      assert_equal [2, 2], [asked.count("102"), asked.count("105")]
      assert_equal 404, engine.unserved.dig("102", "http_status")
      refute engine.unserved.fetch("105").key?("http_status"), "an unreadable body has no status to record"
      assert_match(/unexpected token/, engine.unserved.dig("105", "note"))
      assert_match(/NOT SERVED upstream: 102 HTTP 404; 105 unreadable/, report.lines.join("\n"))
      on_disk = JSON.parse(File.read(engine.ledger_path))
      assert_equal %w[102 105], on_disk.fetch(PC::UNSERVED).keys, "the engine's own section, beside the classes"
      assert_equal %w[denied empty timeout-stuck], spec.class_names, "no lane class was added"
    end
  end

  def test_a_refusal_a_rate_limit_or_a_lost_connection_still_stops_the_read
    ["HTTP 403 for https://e.org/103", "HTTP 429 for https://e.org/103",
     "transport error for https://e.org/103: Connection reset by peer"].each do |message|
      Dir.mktmpdir do |dir|
        engine, asked = raising_engine(dir, { "103" => Nabu::FetchError.new(message) })
        error = assert_raises(Nabu::FetchError) { engine.slice! }
        assert_equal message, error.message
        assert_equal 1, asked.count("103"), "no second ask of a refusal"
        assert_empty engine.unserved
      end
    end
  end

  def test_a_record_a_whole_site_block_made_is_handed_back
    Dir.mktmpdir do |dir|
      stores[dir] << "101"
      down = PC_IDS.to_h { |id| [id, Nabu::FetchError.new("HTTP 503 for https://e.org/#{id}")] }
      engine, asked = raising_engine(dir, down, slice: 2)
      report = engine.slice!
      assert_equal %w[102 102 103 103 101], asked, "two ids asked twice each, then the held id re-probed"
      assert_equal :upstream_refusing, report.classification, "a held id unservable too: the site, not the ids"
      assert_equal 2, report.handed_back
      assert_empty engine.unserved, "the records the outage made are handed back"
      assert_empty report.unserved
      assert_equal "102", engine.diagnose.frontier, "the next slice asks them again"
    end
  end

  def test_a_slice_ending_on_unservable_ids_records_them
    Dir.mktmpdir do |dir|
      engine, = raising_engine(dir, { "102" => Nabu::FetchError.new("HTTP 500 for https://e.org/102"),
                                      "103" => Nabu::FetchError.new("HTTP 500 for https://e.org/103") }, slice: 3)
      report = engine.slice!
      assert_equal :yield, report.classification
      assert_equal %w[102 103], engine.unserved.keys, "staged at the slice's end: recorded, asked again next sync"
      assert_predicate report, :reconciles?
    end
  end

  def test_a_lanes_old_server_error_class_hands_its_ids_to_the_unserved_record
    Dir.mktmpdir do |dir|
      old = spec(slice: 12).with(subclasses: { timeout: ["server-error"] }, unserved_from: ["server-error"])
      File.write(File.join(dir, old.ledger_file),
                 JSON.generate("denied" => [], "empty" => [], "timeout-stuck" => [], "server-error" => %w[102 103 104]))
      stores[dir].merge(PC_IDS - %w[102 103 104])
      asked, script = pc_upstream(%w[102 103 104].to_h { |id| [id, :unserved] })
      engine = fake_engine(dir: dir, ids: PC_IDS, script: script, spec: old)
      assert_equal %w[102 103 104], engine.unserved.keys, "read as recorded before"
      report = engine.slice!
      refute_predicate report, :outage_aborted?, "three asked again in a row are no run"
      assert_equal([2, 2, 2], %w[102 103 104].map { |id| asked.count(id) })
      assert_empty engine.ledger.fetch("server-error")
      assert_equal [], JSON.parse(File.read(engine.ledger_path)).fetch("server-error"), "the old class empties"
      assert_equal %w[102 103 104], engine.unserved.keys
      assert_raises(ArgumentError) { spec.with(unserved_from: ["nope"]) }
    end
  end

  def test_the_engine_owns_the_unserved_name
    assert_raises(ArgumentError) { spec.with(classes: { denied: PC::UNSERVED }) }
    assert_raises(ArgumentError) { spec.with(subclasses: { denied: [PC::UNSERVED] }) }
    unserved = PC::Outcome.from_body(:unserved, http_status: 500, body: "")
    assert_predicate unserved, :unserved?
    assert_raises(ArgumentError) { PC::Outcome.new(status: :unserved, ledger_class: "x") }
  end
end

# The whole conformance suite again over a lane that declares the outage
# breaker (timeouts staged, a run of three aborts) — so the OUTAGE LAW runs
# against the engine itself, and every other pin holds with the breaker on.
class PacedCrawlOutageLaneTest < Minitest::Test
  include PacedCrawlConformance

  PC = Nabu::PacedCrawl

  def stores = @stores ||= Hash.new { |hash, dir| hash[dir] = Set.new }

  def paced_crawl_engine(dir:, ids:, slice:, script:)
    store = stores[dir]
    lane = PC::Spec.new(
      name: "items", ledger_file: ".items-crawl.json",
      classes: { denied: "denied", empty: "empty", timeout: "timeout-stuck" },
      delay: 0, slice: slice, timeout_backoff: 0, outage_statuses: [:timeout], outage_run: 3,
      schedule: PC::Schedule.new(cadence: :per_phase, slices_per_phase: 2, stop_after_zero_slices: 3)
    )
    PC::Engine.new(
      spec: lane, dir: dir, universe: -> { ids }, held: ->(id) { store.include?(id) }, sleeper: ->(_) {},
      fetch_one: lambda do |id|
        next pcd_fake_drop(id) if @pcd_dropped

        case script.call(id)
        when :ok then (store << id) && PC::Outcome.from_body(:ok, http_status: 200, body: "{}")
        when :denied then PC::Outcome.from_body(:denied, http_status: 403, body: PC_REFUSAL_BODY)
        when :empty then PC::Outcome.from_body(:empty, http_status: 200, body: "{}")
        when :timeout then PC::Outcome.new(status: :timeout)
        when :fatal then raise Nabu::FetchError, "transport error for #{id}: certificate verify failed"
        when :unserved then raise Nabu::FetchError, "HTTP 500 for #{id}"
        end
      end
    )
  end

  def paced_crawl_hold!(dir, id) = stores[dir] << id

  # The dropped-wire law's transport for the fake lanes: the words a real
  # lane's transport error carries, read by the shared rule.
  def pcd_with_dropped_wire(error)
    @pcd_dropped = error
    yield
  ensure
    @pcd_dropped = nil
  end

  def pcd_fake_drop(id) = PC.timeout_outcome(Nabu::FetchError.new("transport error for #{id}: #{@pcd_dropped.message}"))
end
