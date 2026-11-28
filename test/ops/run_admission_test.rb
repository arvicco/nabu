# frozen_string_literal: true

require "test_helper"

# The overlap table (Nabu::Ops::RunAdmission): given the kind about to start
# and the live runs, admit or refuse with one line. Every kind maps to one
# resource class; the class pair decides.
class RunAdmissionTest < Minitest::Test
  A = Nabu::Ops::RunAdmission

  def run_of(kind, scope = "x", pid: 100)
    A::LiveRun.new(kind: kind, scope: scope, pid: pid, label: nil)
  end

  def decide(kind, *live, scope: "x") = A.decide(kind: kind, scope: scope, live: live)

  def test_every_card_kind_has_a_class
    assert_equal Nabu::Ops::RunCards::KINDS.sort, A::CLASSES.keys.sort
    A::CLASSES.each_value { |klass| assert_includes A::RESOURCE_CLASSES, klass }
  end

  def test_the_table_is_complete_over_the_resource_classes
    A::RESOURCE_CLASSES.each do |starting|
      assert_equal A::RESOURCE_CLASSES.sort, A::RULES.fetch(starting).keys.sort, "row #{starting}"
    end
  end

  def test_nothing_live_admits_everything
    Nabu::Ops::RunCards::KINDS.each { |kind| assert decide(kind).admit?, kind }
  end

  # The rebuild column: only fetch-only work shares the box with a rebuild.
  def test_a_live_rebuild_refuses_every_catalog_index_and_side_store_start
    rebuild = run_of("rebuild", "corpus", pid: 7)
    %w[sync load index maintain embed lemma reuse rebuild].each do |kind|
      verdict = decide(kind, rebuild)
      refute verdict.admit?, kind
      assert_match(/a rebuild is running \(pid 7\)/, verdict.reason)
    end
    verdict = decide("crawl", rebuild)
    assert verdict.admit?
    assert_match(/rebuild.*named, not blocking|fetch-only/, verdict.notes.join)
  end

  def test_a_crawl_shares_the_box_with_everything_but_a_crawl_of_its_own_source
    crawl = run_of("crawl", "wellcome")
    %w[sync load index maintain embed lemma reuse rebuild].each { |kind| assert decide(kind, crawl).admit?, kind }
    assert decide("crawl", crawl, scope: "other").admit?
    verdict = decide("crawl", crawl, scope: "wellcome")
    refute verdict.admit?
    assert_match(/a crawl of wellcome is running \(pid 100\)/, verdict.reason)
  end

  def test_catalog_writers_queue_on_the_write_window_rather_than_refuse
    verdict = decide("sync", run_of("sync", "a"))
    assert verdict.admit?
    assert_match(/queues behind/, verdict.notes.join)
    assert decide("sync", run_of("index", "a")).admit?
    assert decide("index", run_of("sync", "a")).admit?
  end

  def test_two_index_writers_never_overlap
    verdict = decide("index", run_of("maintain", "corpus"))
    refute verdict.admit?
    assert_match(/a maintain of corpus is running .* may not start beside an index writer/, verdict.reason)
  end

  def test_side_stores_allow_one_run_per_store
    refute decide("embed", run_of("embed", "corpus")).admit?
    assert decide("embed", run_of("lemma", "lat")).admit?
    assert decide("lemma", run_of("embed", "corpus")).admit?
    assert decide("embed", run_of("sync", "a")).admit?
  end

  def test_a_live_run_of_an_unknown_kind_is_noted_never_judged
    verdict = decide("sync", run_of("teleport"))
    assert verdict.admit?
    assert_match(/teleport/, verdict.notes.join)
  end

  def test_an_unknown_starting_kind_is_a_programming_error
    assert_raises(ArgumentError) { decide("teleport") }
  end

  def test_the_refusal_names_the_live_run_by_its_label_when_it_has_one
    live = A::LiveRun.new(kind: "rebuild", scope: "corpus", pid: nil, label: "rebuild (full) RUNNING since X")
    assert_equal "rebuild (full) RUNNING since X", decide("sync", live).blocker.label
    assert_match(/rebuild \(full\) RUNNING since X/, decide("sync", live).reason)
  end

  def test_live_runs_read_from_cards
    card = Nabu::Ops::RunCards::Card.new(id: "c1", kind: "crawl", scope: "w", pid: 5, state: "running",
                                         recorded_state: "running", started_at: Time.now, heartbeat_at: nil,
                                         finished_at: nil, log: nil, price_seconds: nil, price_note: nil,
                                         started_by: "owner", exit_status: nil, result: nil, heartbeat_every: nil,
                                         path: "/x")
    live = A::LiveRun.from_card(card)
    assert_equal ["crawl", "w", 5], [live.kind, live.scope, live.pid]
    assert_match(/run card c1/, live.describe)
  end

  def test_class_level_admission_answers_for_the_rebuild_preflight
    refute A.admits_class?(starting: "rebuild", live_class: :catalog_writer)
    refute A.admits_class?(starting: "rebuild", live_class: :index_writer)
    refute A.admits_class?(starting: "rebuild", live_class: :rebuild)
    refute A.admits_class?(starting: "rebuild", live_class: :side_store)
    assert A.admits_class?(starting: "rebuild", live_class: :fetch_only)
  end
end
