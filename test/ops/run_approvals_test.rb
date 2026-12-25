# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "yaml"
require "nabu/ops/run_approvals"

# The run requests (Nabu::Ops::RunApprovals, format 3): the loop's ask
# before a long job, the owner's answer, the runs the job took and its
# outcome — one small YAML card each under local/config/run_requests/,
# written only by this gateway. Four states, seven outcomes; the limits
# are checked here and by the runner's Guard, never left to the starter.
class RunApprovalsTest < Minitest::Test
  A = Nabu::Ops::RunApprovals
  S = RunRequestSeed

  def setup
    @tmp = Dir.mktmpdir("run-requests")
    @now = Time.utc(2026, 11, 29, 12, 0, 0)
    @alive = {}
    @register = File.join(@tmp, "register.md")
  end

  def teardown
    FileUtils.rm_rf(@tmp)
  end

  def gateway(register: nil)
    A.new(dir: A.dir(File.join(@tmp, "local")), now: -> { @now }, alive: ->(pid) { @alive[pid] }, register: register)
  end

  def limits(**fields) = A::Limits.new(**fields)

  def ask(kind: "load", scope: "skvr", hours: 2, **fields)
    S.ask!(gateway, kind: kind, scope: scope, hours: hours,
                    **fields)
  end

  def answered(kind: "embed", scope: "corpus", hours: 2, **fields)
    S.answered!(gateway, kind: kind, scope: scope, hours: hours, **fields)
  end

  def yes(name, **) = gateway.answer_yes!(name, started_by: "owner", terminal: true, **)

  # -- filing a request ----------------------------------------------------------

  def test_a_request_is_its_own_format_three_card_named_by_its_source
    card = ask(queue_row: "row-1", decision: "the open question")
    path = File.join(@tmp, "local", "config", "run_requests", "skvr.yml")
    assert File.file?(path), "a load is named by its source"
    data = YAML.safe_load_file(path)
    assert_equal 3, data["format"]
    assert_equal A::FIELDS + ["format"], data.keys, "every field, in the one order"
    assert_empty A.problems(data)
    assert_equal ["skvr", 1, "asked", "load", "skvr", 7200.0, "row-1", "the open question"],
                 [card.name, card.number, card.state, card.kind, card.scope, card.limit_seconds, card.queue_row,
                  card.decision]
    assert_equal ["loop", false, @now], [card.asked.by, card.asked.terminal, card.asked.at]
    assert_equal "starts at once: `sync skvr --parse-only`; the log path is printed; the alarm rings when it ends",
                 card.on_yes
    assert_equal "nothing runs; the source stays fetched and unloaded, on queue row row-1", card.on_no
    assert_equal "load the test source", card.title
  end

  def test_a_request_missing_a_required_field_is_refused_naming_it
    %i[what follows why_asked changes basis limit_reason].each do |field|
      error = assert_raises(A::Refused) { ask(field => (field == :changes ? {} : "  ")) }
      assert_equal "a request needs its #{field}", error.message
    end
    assert_equal "skvr", ask(estimate_seconds: nil, basis: "unpriced: no ledger row").name,
                 "no estimate is allowed beside a basis saying why"
    assert_match(/rebuild is not a kind the loop may ask to start/,
                 assert_raises(A::Refused) { ask(kind: "rebuild", scope: "x") }.message)
    assert_match(/a maintain run meters hours only — no passages limit/,
                 assert_raises(A::Refused) { ask(kind: "maintain", scope: "c", limits: limits(passages: 9)) }.message)
  end

  def test_an_open_card_of_the_same_job_is_returned_instead_of_a_second
    first, fresh = gateway.request!(kind: "load", scope: "skvr", **S.fields)
    assert fresh
    again, fresh = gateway.request!(kind: "load", scope: "skvr", **S.fields(what: "asked twice"))
    refute fresh
    assert_equal first.name, again.name
    crawl = ask(kind: "crawl", scope: "Hawramani Lexicon")
    assert_equal ["crawl-hawramani-lexicon", 2], [crawl.name, crawl.number], "any other kind: <kind>-<scope>"
  end

  # Names repeat as -2, -3 — forever: a name never moves to another card.
  def test_names_collide_into_dash_two_and_three_and_never_move
    first = ask(scope: "tlhdig")
    gateway.answer_no!(first.name, started_by: "owner", terminal: true)
    second = ask(scope: "tlhdig")
    gateway.withdraw!(second.name, reason: "a duplicate", started_by: "loop", terminal: false)
    third = ask(scope: "tlhdig")
    assert_equal %w[tlhdig tlhdig-2 tlhdig-3], [first.name, second.name, third.name]
    assert_equal "refused", gateway.find("tlhdig").outcome, "the first name still finds the first card"
  end

  # -- the four states and the seven outcomes -------------------------------------

  def test_yes_answers_an_asked_card_and_only_the_owner_answers
    card = ask
    assert_equal A::OWNER_ONLY,
                 assert_raises(A::Refused) {
                   gateway.answer_yes!(card.name, started_by: "loop", terminal: false)
                 }.message
    answered = yes(card.name, limits: limits(hours: 5), words: "yes skvr --hours 5")
    assert_equal ["answered", 5.0, 18_000.0, "yes skvr --hours 5", "yes", true],
                 [answered.state, answered.limits.hours, answered.answer.limit_given, answered.answer.words,
                  answered.answer.verb, answered.answer.terminal]
    assert_equal [answered.name], gateway.matching(kind: "load", scope: "skvr").map(&:name)
    assert_match(/skvr is answered — only an asked request is answered yes/,
                 assert_raises(A::Refused) { yes(card.name) }.message)
  end

  def test_a_run_moves_it_to_running_and_its_end_to_ended_with_the_outcome
    name = answered(kind: "load", scope: "alpha", hours: 1)
    @alive[11] = true
    gateway.begin_run!(name, run_id: "r1", pid: 11, log: "/logs/r1.log")
    card = gateway.find(name)
    assert_equal ["running", "r1", "/logs/r1.log"], [card.state, card.runs.first.card, card.runs.first.log]
    gateway.end_run!(name, run_id: "r1", ending: "finished", seconds: 600, bytes: nil, passages: nil,
                           exit_status: 0, result: "load alpha done: sync --parse-only — indexed 40 passages (10m)")
    ended = gateway.find(name)
    assert_equal ["ended", "succeeded", "indexed 40 passages (10m)", { "seconds" => 600.0, "of" => 3600.0 }],
                 [ended.state, ended.outcome, ended.outcome_note, ended.used]
    assert_equal "load alpha done: sync --parse-only — indexed 40 passages (10m)", ended.result
    assert_equal @now, ended.ended_at
    assert_match(/alpha ended on 2026-11-29: succeeded/,
                 assert_raises(A::Refused) { gateway.begin_run!(name, run_id: "r2", pid: 12) }.message)
  end

  def test_a_run_s_end_decides_failed_and_stopped_and_a_crawl_succeeds_only_at_its_cone_s_end
    ends = { "failed" => ["finished", 1, nil], "stopped" => ["stopped", 0, nil],
             "short" => ["finished", 0, nil], "done" => ["finished", 0, "the crawl reported its cone exhausted"] }
    outcomes = ends.to_h do |scope, (ending, status, finished)|
      name = answered(kind: "crawl", scope: scope)
      gateway.begin_run!(name, run_id: "r-#{scope}", pid: 1)
      gateway.end_run!(name, run_id: "r-#{scope}", ending: ending, seconds: 5, bytes: nil, passages: nil,
                             exit_status: status, finished: finished, result: "SUMMARY — #{scope}")
      [scope, gateway.find(name).outcome]
    end
    assert_equal({ "failed" => "failed", "stopped" => "stopped", "short" => "stopped", "done" => "succeeded" },
                 outcomes)
  end

  # A plain sync that did what an answered request describes ends it
  # (succeeded, saying so) — the card never reads "not started" over a
  # job that is done. Only answered cards of exactly that kind and scope;
  # an asked card waits for its answer and a running one for its run.
  def test_a_sync_that_did_the_job_closes_the_answered_card_and_nothing_else
    done = answered(kind: "crawl", scope: "gutorglyn")
    other_kind = answered(kind: "load", scope: "gutorglyn")
    other_scope = answered(kind: "crawl", scope: "ecg")
    asked = ask(kind: "crawl", scope: "korpus16").name
    running = answered(kind: "crawl", scope: "damos")
    @alive[11] = true
    gateway.begin_run!(running, run_id: "r1", pid: 11)

    closed = %w[gutorglyn korpus16 damos].flat_map do |scope|
      gateway.close_by_sync!(kind: "crawl", scope: scope, done: "bin/nabu sync #{scope} on 2026-11-29")
    end
    assert_equal [done], closed.map(&:name)
    card = gateway.find(done)
    assert_equal ["ended", "succeeded", "done by bin/nabu sync gutorglyn on 2026-11-29 (no run under the card)"],
                 [card.state, card.outcome, card.outcome_note]
    assert_equal(%w[answered answered asked running],
                 [other_kind, other_scope, asked, running].map { |name| gateway.find(name).state })
  end

  def test_no_refuses_an_asked_card_and_cancels_an_answered_or_running_one_stopping_its_run
    asked = ask(scope: "erab")
    refused, verb = gateway.answer_no!(asked.name, started_by: "owner", terminal: true)
    assert_equal [:refused, "ended", "refused", "no", "no erab"],
                 [verb, refused.state, refused.outcome, refused.answer.verb, refused.answer.words]
    assert_match(/erab is already ended \(refused\)/,
                 assert_raises(A::Refused) { gateway.answer_no!("erab", started_by: "owner", terminal: true) }.message)

    name = answered(kind: "crawl", scope: "e-rara", hours: 10)
    clock = [0.0]
    guard = A::Guard.begin!(approvals: gateway, approval_id: name, run_id: "r1", pid: 11, clock: -> { clock.first })
    assert_equal A::OWNER_ONLY,
                 assert_raises(A::Refused) { gateway.answer_no!(name, started_by: "loop", terminal: false) }.message
    cancelled, verb = gateway.answer_no!(name, started_by: "owner", terminal: true)
    assert_equal [:cancelled, "cancelled", "cancelled by the owner while it ran"],
                 [verb, cancelled.outcome, cancelled.outcome_note]
    clock[0] = A::TICK.to_f
    assert_equal "request #{name} ended (cancelled: cancelled by the owner while it ran) — the run stops", guard.check
    guard.finish!(ending: "stopped", exit_status: 130, result: "stopped")
    assert_equal "cancelled", gateway.find(name).outcome, "the run's end never rewrites an outcome"
  end

  def test_withdraw_only_reduces_and_gate_expires_what_is_still_asked
    asked = ask(scope: "ud")
    error = assert_raises(A::Refused) { gateway.withdraw!("ud", reason: " ", started_by: "loop", terminal: false) }
    assert_match(/gives its reason/, error.message)
    withdrawn = gateway.withdraw!(asked.name, reason: "moot: ran outside the request", started_by: "loop",
                                              terminal: false)
    assert_equal ["withdrawn", "withdrawn by the loop: moot: ran outside the request"],
                 [withdrawn.outcome, withdrawn.outcome_note]

    running = answered(kind: "load", scope: "live")
    gateway.begin_run!(running, run_id: "r1", pid: 1)
    assert_match(/live is running — only an asked or answered request is withdrawn/,
                 assert_raises(A::Refused) do
                   gateway.withdraw!(running, reason: "x", started_by: "loop", terminal: false)
                 end.message)

    ask(scope: "skvr")
    answered(kind: "load", scope: "kept")
    @now += 3600
    expired = gateway.gate!(tally_seconds: 1200)
    assert_equal %w[skvr], expired.map(&:name), "only an asked card expires; answered and running stay"
    assert_equal ["expired", @now], [gateway.find("skvr").outcome, gateway.find("skvr").ended_at]
    assert_equal({ "at" => @now, "tally_seconds" => 1200.0 }, gateway.gate_mark)
    assert_equal 4, gateway.all.size, "the gate mark is no card"
  end

  # -- resolving what the owner types ----------------------------------------------

  def test_resolve_by_name_base_number_and_basket_never_guessing
    ask(scope: "tlhdig")
    gateway.answer_no!("tlhdig", started_by: "owner", terminal: true)
    open = ask(scope: "tlhdig")
    assert_equal(["tlhdig-2", "(the only open request for tlhdig)"],
                 gateway.resolve("tlhdig", states: %w[asked]).then { |r| [r.cards.first.name, r.note] })
    assert_equal(["tlhdig-2", "(earlier number 2 is tlhdig-2)"],
                 gateway.resolve("2", states: %w[asked]).then { |r| [r.cards.first.name, r.note] })
    assert_equal ["tlhdig"], gateway.resolve("tlhdig").cards.map(&:name), "the exact name in any state"

    yes(open.name)
    ask(scope: "tlhdig-2-print")
    assert_equal %w[tlhdig-2], gateway.resolve("tlhdig", states: %w[answered]).cards.map(&:name)
    gateway.answer_no!("tlhdig-2", started_by: "owner", terminal: true)
    ask(scope: "alpha")
    gateway.answer_no!("alpha", started_by: "owner", terminal: true)
    ask(scope: "alpha-2")
    ask(scope: "alpha")
    error = assert_raises(A::Refused) { gateway.resolve("alpha", states: %w[asked answered]) }
    assert_equal "\"alpha\" names 2 requests — say which: alpha-2 (asked), alpha-3 (asked)", error.message

    ask(scope: "skvr", basket: "first-loads-2026-12-23")
    ask(scope: "erab", basket: "first-loads-2026-12-23")
    basket = gateway.resolve("first-loads-2026-12-23", states: %w[asked])
    assert_equal ["first-loads-2026-12-23", %w[skvr erab]], [basket.basket, basket.cards.map(&:name)]
    assert_match(/no request named "nothing"/, assert_raises(A::Refused) { gateway.resolve("nothing") }.message)
  end

  # -- limits and accounting (the runner's side) ----------------------------------------

  def test_the_hours_limit_and_the_other_meters_bound_their_own_meter
    name = answered(hours: 2, limits: limits(passages: 500, bytes: 1_000))
    budget = gateway.remaining(gateway.find(name))
    assert_equal [7200.0, 500, 1_000], [budget.seconds, budget.passages, budget.bytes]
  end

  def test_a_share_is_of_the_whole_measured_at_the_first_start_and_frozen_there
    name = answered(hours: 10, limits: limits(share_percent: 10, share_of: "unembedded"))
    assert gateway.find(name).whole_unmeasured?
    assert_match(/the share's whole \(unembedded\) is not measured yet/,
                 assert_raises(A::Refused) { gateway.begin_run!(name, run_id: "r1", pid: 1) }.message)
    gateway.record_whole!(name, name: "unembedded", value: 12_345, run: "r1")
    gateway.record_whole!(name, name: "unembedded", value: 99_999, run: "r2")
    assert_equal 1_234, gateway.remaining(gateway.find(name)).passages, "10% of the first measure, rounded down"
  end

  def test_restarts_after_a_died_run_are_charged_and_never_add_up_past_the_limit
    name = answered(hours: 2, limits: limits(passages: 1_000, bytes: 10_000))
    @alive[11] = true
    gateway.begin_run!(name, run_id: "r1", pid: 11, size: -> { 100 })
    gateway.progress!(name, run_id: "r1", seconds: 600, bytes: 200)
    @alive[11] = false
    used = gateway.consumed(gateway.find(name), size_now: 2_100)
    assert_equal [600.0 + A::TICK, 1_000, 2_000], [used.seconds, used.passages, used.bytes]
    error = assert_raises(A::Refused) { gateway.begin_run!(name, run_id: "r2", pid: 12, size: -> { 2_100 }) }
    assert_equal "embed-corpus: its passages limit is spent (1,000 of 1,000)", error.message
    assert_equal(["stopped", "its passages limit is spent (1,000 of 1,000)"],
                 gateway.find(name).then { |card| [card.outcome, card.outcome_note] })

    timed = answered(kind: "lemma", scope: "lat", hours: 2)
    @alive[21] = true
    gateway.begin_run!(timed, run_id: "t1", pid: 21)
    @alive[21] = false
    budget = gateway.begin_run!(timed, run_id: "t2", pid: 22)
    assert_equal 7200.0 - A::TICK, budget.seconds, "a died run is settled and charged; the job runs on"
    assert_equal(["running", %w[died]], gateway.find(timed).then do |card|
      [card.state, card.runs.filter_map(&:ending)]
    end)
  end

  def test_the_guard_stops_at_its_hours_and_bytes_and_names_passages
    name = answered(hours: 1)
    clock = [0.0]
    guard = A::Guard.begin!(approvals: gateway, approval_id: name, run_id: "r1", pid: 11, clock: -> { clock.first })
    clock[0] = 3599.0
    assert_nil guard.check
    clock[0] = 3600.0
    assert_equal "limit reached — hours: this run's 1h under request #{name} is spent", guard.check
    guard.finish!(ending: "stopped", exit_status: 0, result: "stopped at its limit")
    assert_equal(["stopped", 3600.0], gateway.find(name).then { |card| [card.outcome, card.runs.first.spent_seconds] })

    bytes = answered(kind: "reuse", scope: "lat", hours: 10, limits: limits(bytes: 1_000))
    size = [5_000]
    guard = A::Guard.begin!(approvals: gateway, approval_id: bytes, run_id: "r2", pid: 12, size: -> { size.first },
                            clock: -> { clock.first })
    size[0] = 6_500
    clock[0] += A::TICK
    assert_equal "limit reached — bytes: +1500 of this run's 1000 under request #{bytes}", guard.check

    counted = answered(kind: "lemma", scope: "grc", hours: 1, limits: limits(passages: 40))
    guard = A::Guard.begin!(approvals: gateway, approval_id: counted, run_id: "r3", pid: 13, clock: -> { 0.0 })
    assert_equal "limit reached — passages: 40 of this run's 40 under request #{counted}", guard.passages_reason(40)
  end

  # A copy carried to another box: the open run belongs to a process on
  # the origin box — closed "carried", pid stripped, charged like a died run.
  def test_carrying_a_copy_closes_its_open_runs_and_keeps_the_terms
    name = answered(kind: "crawl", scope: "e-rara", hours: 10)
    @alive[11] = true
    gateway.begin_run!(name, run_id: "r1", pid: 11)
    gateway.progress!(name, run_id: "r1", seconds: 1800, bytes: nil)
    id = gateway.find(name).id
    assert_equal [id], gateway.carry_open_runs!
    entry = gateway.find(name).runs.first
    assert_equal [nil, "carried", 1800.0 + A::TICK], [entry.pid, entry.ending, entry.spent_seconds]
    bytes = File.read(gateway.find(name).path)
    assert_empty gateway.carry_open_runs!
    assert_equal bytes, File.read(gateway.find(name).path)
  end

  # -- the register render and the readers ----------------------------------------------

  def test_every_state_change_renders_the_register_and_a_progress_write_does_not
    rendering = gateway(register: @register)
    card = S.ask!(rendering, kind: "load", scope: "skvr")
    assert_match(/^## Asked \(1\)$/, File.read(@register))
    rendering.answer_yes!(card.name, started_by: "owner", terminal: true)
    assert_match(/^## Answered \(1\)$/, File.read(@register))
    rendering.begin_run!(card.name, run_id: "r1", pid: 1)
    assert_match(/^## Running \(1\)$/, File.read(@register))
    File.write(@register, "hand edit")
    rendering.progress!(card.name, run_id: "r1", seconds: 60, bytes: nil)
    assert_equal "hand edit", File.read(@register), "a progress write (every minute) never renders"
    rendering.end_run!(card.name, run_id: "r1", ending: "finished", seconds: 60, bytes: nil, passages: nil,
                                  exit_status: 0, result: "done")
    assert_match(/^## Ended \(1\) — since the last gate: 0 · earlier: 1$/, File.read(@register))
    assert_equal "register not rendered: no `boards.run_requests` in the settings overlay", gateway.render!
  end

  # The register's header states the phase's allowance for longer jobs
  # and how much of it the loop has used since the gate mark: the loop's
  # unasked starts priced over the line (run cards), nothing else.
  def test_the_register_states_the_allowance_and_what_is_used_since_the_gate
    require "nabu/ops/run_cards"
    rendering = gateway(register: @register)
    runs = Nabu::Ops::RunCards.new(dir: Nabu::Ops::RunCards.dir(File.join(@tmp, "local")), now: -> { @now })
    runs.start!(kind: "load", scope: "old", pid: 1, started_by: "loop", price_seconds: 50 * 60, price_note: "x")
    @now += 60
    rendering.gate!
    @now += 60
    runs.start!(kind: "load", scope: "oracc", pid: 2, started_by: "loop", price_seconds: 42 * 60, price_note: "x")
    runs.start!(kind: "load", scope: "small", pid: 3, started_by: "loop", price_seconds: 10 * 60, price_note: "x")
    runs.start!(kind: "load", scope: "mine", pid: 4, started_by: "owner", price_seconds: 90 * 60, price_note: "x")
    rendering.render!
    assert_match(/allowance for longer jobs \(1h a phase, counted from the last gate; 42m used\)/, File.read(@register))
  end

  def test_a_card_in_an_older_shape_is_never_read
    dir = A.dir(File.join(@tmp, "local"))
    FileUtils.mkdir_p(dir)
    File.write(File.join(dir, "old.yml"), YAML.dump("id" => "old", "name" => "old", "format" => 2, "runs" => []))
    assert_match(%r{old\.yml: format 2, not 3 — bin/nabu requests migrate},
                 assert_raises(A::Error) { gateway.all }.message)
  end

  def test_an_unreadable_file_blocks_no_write_of_another
    name = answered(hours: 2)
    gateway.begin_run!(name, run_id: "r1", pid: 11)
    File.write(File.join(A.dir(File.join(@tmp, "local")), "broken.yml"), "- just\n- a list\n")
    gateway.progress!(name, run_id: "r1", seconds: 60, bytes: nil)
    assert_equal 60.0, A.new(dir: A.dir(File.join(@tmp, "local")), register: nil).find(name).runs.first.spent_seconds
    assert_match(/broken\.yml: not a mapping/, assert_raises(A::Error) { gateway.all }.message)
  end
end
