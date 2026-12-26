# frozen_string_literal: true

require "fileutils"
require "tmpdir"

require_relative "paced_crawl_dropped_wire_law"

# THE UNSERVED LAW (Nabu::PacedCrawl::UNSERVED), proved through each paced
# lane's REAL wiring: one id upstream cannot serve never stops a read. The
# id is asked once more, then recorded as not served with its HTTP status
# and date, the read goes on, and the next engine (the next sync) asks it
# again; a run of UNSERVED_RUN such ids, or more than UNSERVED_MAX in one
# slice, still stops the slice (an outage abort, the run unrecorded).
#
# PacedCrawlConformance includes this module, so every lane under the
# conformance suite runs it; a paced adapter test without the full suite
# includes PacedCrawlUnservedWiring (below), which builds the hooks from
# the lane's real engine. Hooks (the conformance suite's own):
#
#   paced_crawl_engine(dir:, ids:, slice:, script:) -> an Engine over +dir+
#       whose universe is +ids+; +script+ ->(id) answers :ok (a servable
#       payload) or :unserved — the lane's transport answering THAT ONE id
#       with an HTTP 500 (whatever the lane does with it: let RedirectFollow
#       raise, or map it to an :unserved Outcome itself).
#   paced_crawl_hold!(dir, id) -> place +id+'s payload as held.
#   pcu_ids -> twelve ids of the lane's shape (default "101".."112").
module PacedCrawlUnservedLaw
  PCU = Nabu::PacedCrawl
  PCU_IDS = (101..112).map(&:to_s).freeze

  def pcu_ids = PCU_IDS

  def pcu_engine(dir, answers:, slice: pcu_ids.size)
    asked = []
    script = lambda do |id|
      asked << id
      answers.fetch(id, :ok)
    end
    [paced_crawl_engine(dir: dir, ids: pcu_ids, slice: slice, script: script), asked]
  end

  def test_unserved_law_one_unservable_id_does_not_stop_the_read
    Dir.mktmpdir do |dir|
      ids = pcu_ids
      paced_crawl_hold!(dir, ids[0])
      engine, asked = pcu_engine(dir, answers: { ids[2] => :unserved })
      report = engine.slice!
      assert_equal 2, asked.count(ids[2]), "the unservable id is asked once more, then recorded"
      assert_includes asked, ids[11], "the read went on past it to the end of the cone"
      assert_equal 10, report.ok
      assert_equal :yield, report.classification
      assert_predicate report, :reconciles?
      record = engine.unserved.fetch(ids[2])
      assert_equal 500, record["http_status"], "the record carries the status upstream answered"
      assert_match(/\A\d{4}-\d\d-\d\dT/, record["at"], "…and the date it was asked")
      assert_equal [ids[2]], engine.unserved.keys
      assert(engine.ledger.values.flatten.none?(ids[2]), "not a lane verdict: no ledger class holds it")
      text = report.lines.join("\n")
      assert_includes text, "NOT SERVED upstream: #{ids[2]} HTTP 500"
      assert_match(/\[[^\]]*unserved 1\]/, text, "the reconciliation counts the record")
    end
  end

  def test_unserved_law_the_next_engine_asks_a_recorded_id_again
    Dir.mktmpdir do |dir|
      ids = pcu_ids
      bad = [ids[1], ids[4], ids[7]]
      answers = bad.to_h { |id| [id, :unserved] }
      first, = pcu_engine(dir, answers: answers)
      first.slice!
      since = first.unserved.transform_values { |meta| meta["since"] }
      assert_equal bad.sort, since.keys

      still, asked = pcu_engine(dir, answers: answers)
      report = still.slice!
      assert_equal [2, 2, 2], bad.map { |id| asked.count(id) },
                   "each recorded id is asked again (and once more) — the three in a row stop nothing"
      refute_predicate report, :outage_aborted?, "ids asked again count toward no breaker"
      assert_equal since, still.unserved.transform_values { |meta| meta["since"] }, "the first date is kept"
      assert(report.unserved.all? { |entry| entry[:again] })

      served, = pcu_engine(dir, answers: {})
      served.slice!
      assert_empty served.unserved, "served at last: held, the record gone"
      assert_predicate served.diagnose, :reconciles?
    end
  end

  def test_unserved_law_a_run_of_unservable_ids_stops_the_slice_unrecorded
    Dir.mktmpdir do |dir|
      ids = pcu_ids
      run = ids[1, PCU::UNSERVED_RUN]
      engine, asked = pcu_engine(dir, answers: run.to_h { |id| [id, :unserved] })
      report = engine.slice!
      assert_equal :outage_abort, report.classification
      assert_predicate report, :outage_aborted?
      assert_equal run, report.outage[:ids]
      assert_empty engine.unserved, "the run is dropped unrecorded"
      refute_includes asked, ids[1 + PCU::UNSERVED_RUN], "the slice stopped at the run's last id"
      assert_match(/OUTAGE ABORT: #{PCU::UNSERVED_RUN} unservable id\(s\) in a row/, report.lines.join("\n"))

      resumed, = pcu_engine(dir, answers: {}, slice: 1)
      assert_equal run.first, resumed.slice!.frontier[:before], "the next slice asks the run again"
    end
  end

  def test_unserved_law_too_many_in_one_slice_stops_it
    Dir.mktmpdir do |dir|
      scattered = pcu_ids.each_slice(2).map(&:first).first(PCU::UNSERVED_MAX + 1)
      engine, = pcu_engine(dir, answers: scattered.to_h { |id| [id, :unserved] })
      report = engine.slice!
      assert_predicate report, :outage_aborted?
      assert_equal scattered.first(PCU::UNSERVED_MAX).sort, engine.unserved.keys, "those before the bound stay recorded"
      assert_match(/more than #{PCU::UNSERVED_MAX}/, report.lines.join("\n"))
    end
  end
end

# The unserved law's hooks built from a lane's REAL engine, for a paced
# adapter test that does not carry the full conformance suite. The test
# defines one hook:
#
#   pcu_lane(dir) -> [engine, ->(id) { the path that holds id's payload }]
#
# The engine's universe and slice are replaced (Engine#rewire); an id the
# script answers :unserved goes through the lane's REAL fetch_one against
# an upstream answering every request HTTP 500; an :ok id is a payload
# written where the lane's held? oracle looks.
module PacedCrawlUnservedWiring
  include PacedCrawlUnservedLaw
  include PacedCrawlDroppedWireLaw

  def pcu_lane(_dir) = flunk("#{self.class} must define #pcu_lane(dir) -> [engine, held_path]")

  def paced_crawl_engine(dir:, ids:, slice:, script:)
    stub_request(:any, /./).to_return(status: 500, body: "Internal Server Error")
    engine, path = pcu_lane(dir)
    engine.rewire(
      universe: -> { ids }, spec: engine.spec.with(slice: slice, delay: 0.0, timeout_backoff: 0.0),
      fetch_one: lambda do |id, original|
        next original.call(id) if script.call(id) == :unserved

        pcu_write(path.call(id))
        Nabu::PacedCrawl::Outcome.from_body(:ok, http_status: 200, body: "")
      end
    )
  end

  def paced_crawl_hold!(dir, id) = pcu_write(pcu_lane(dir).last.call(id))

  def pcu_write(path)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, "held")
  end
end
