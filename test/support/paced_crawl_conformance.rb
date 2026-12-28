# frozen_string_literal: true

require "json"
require "tmpdir"

require_relative "paced_crawl_unserved_law"
require_relative "paced_crawl_dropped_wire_law"

# Shared conformance suite for paced-crawl lanes (architecture §19). Every
# lane built on Nabu::PacedCrawl includes this module into its test — the
# engine's own test drives it with an in-memory fake; an adapter drives it
# through its REAL wiring (its census file, its held-on-disk rule, its
# transport stubbed by WebMock).
#
# Hooks the including test provides:
#
#   paced_crawl_engine(dir:, ids:, slice:, script:) -> a Nabu::PacedCrawl::Engine
#       over +dir+ whose universe is exactly +ids+ (in that order), whose
#       slice budget is +slice+, with no pacing delay and no backoff. Called
#       several times on the same +dir+ (a resumed crawl is a new engine
#       over the same disk). +script+ is the upstream: ->(id) answering one
#       of :ok / :denied / :empty / :timeout / :unserved / :fatal, which the
#       factory translates into its own transport — :ok a servable payload
#       the lane stores, :denied an HTTP 403 "This PID is not allowed",
#       :empty an empty-but-valid payload, :timeout a transport timeout,
#       :unserved an HTTP 500 on that one id (THE UNSERVED LAW,
#       PacedCrawlUnservedLaw, included here), :fatal a failure that is no
#       answer about the id and no dropped wire (a certificate that fails
#       verification, a bad request) and must abort the slice. A dropped
#       wire (a reset, a TLS stream cut short) is THE DROPPED-WIRE LAW's
#       (PacedCrawlDroppedWireLaw, included here): asked again, never fatal.
#   paced_crawl_hold!(dir, id) -> place +id+'s payload as already held.
#
# Pins (one test method each): held never re-fetched; the one budget —
# every asked id spends a unit whatever it answers; ledgered never retried
# (and timeouts retried timeout_attempts times, then ledgered); resume from
# a kill mid-slice; an idempotent re-slice at the end of the cone; every
# zero-yield class (all-refused with its re-probe and look-ahead,
# upstream-refusing, cone-exhausted, selection-empty raises); the BLOCK LAW
# (a slice refused whole leaves the ledger as it stood, a block begun
# mid-slice hands back its trailing run, per-page refusals while the
# held-id re-probe answers stay ledgered); the frozen
# frontier raises; the report shape incl. the reconciliation triple, its
# loud mismatch, and the persisted last_slice; the offline diagnose; the
# declared schedule. The CODEC LAW (every lane — the flat default satisfies
# it): load∘dump round-trips, foreign sections survive a slice, an
# unreadable ledger reads blank. The OUTAGE LAW (opt-in through the lane's
# outage_statuses; the script's :denied/:empty/:timeout symbols drive the
# outage status): staged-then-committed on recovery, an abort at
# outage_run with nothing ledgered from the run, a kill mid-stage losing
# only the staged items.
module PacedCrawlConformance
  include PacedCrawlUnservedLaw
  include PacedCrawlDroppedWireLaw

  PC_IDS = (101..112).map(&:to_s).freeze
  PC_REFUSAL_BODY = "This PID is not allowed"

  def paced_crawl_engine(dir:, ids:, slice:, script:) # rubocop:disable Lint/UnusedMethodArgument
    flunk "#{self.class} must define #paced_crawl_engine(dir:, ids:, slice:, script:) returning an Engine"
  end

  def paced_crawl_hold!(_dir, _id)
    flunk "#{self.class} must define #paced_crawl_hold!(dir, id) placing the id's payload as held"
  end

  # A recording upstream: answers[id] or +default+; every ask lands in
  # the returned array.
  def pc_upstream(answers = {}, default: :ok)
    asked = []
    [asked, lambda do |id|
      asked << id
      answers.fetch(id, default)
    end]
  end

  def pc_engine(dir, slice:, answers: {}, default: :ok, ids: PC_IDS)
    asked, script = pc_upstream(answers, default: default)
    [paced_crawl_engine(dir: dir, ids: ids, slice: slice, script: script), asked]
  end

  # A lane whose upstream gives no empty verdict — every 200 without its
  # text is an id not served (THE UNSERVED LAW), never ledgered empty for
  # good — answers false, and the suite asks a refusal where it would ask
  # an empty answer.
  def paced_crawl_empty_answer? = true

  def pc_empty = paced_crawl_empty_answer? ? :empty : :denied

  def pc_ledger_on_disk(engine) = JSON.parse(File.read(engine.ledger_path))

  def pc_class(engine, status) = engine.spec.classes.fetch(status)

  # The ids of +status+'s class as they stand on disk, read through the
  # lane's codec (a nested ledger is not one top-level array per class).
  def pc_ledgered_on_disk(engine, status)
    engine.spec.codec.load(pc_ledger_on_disk(engine).except(Nabu::PacedCrawl::LAST_SLICE))
          .fetch(pc_class(engine, status), Set.new).to_a.sort
  end

  # The document the lane's codec writes over a blank ledger for +ids+
  # ({class => ids}; every other class empty).
  def pc_doc(spec, ids = {})
    spec.codec.dump(spec.class_names.to_h { |klass| [klass, Set.new(ids.fetch(klass, []))] }, {})
  end

  def test_paced_crawl_held_ids_are_never_fetched
    Dir.mktmpdir do |dir|
      paced_crawl_hold!(dir, "101")
      paced_crawl_hold!(dir, "102")
      engine, asked = pc_engine(dir, slice: 3)
      report = engine.slice!
      assert_equal %w[103 104 105], asked, "held ids are skipped, the slice takes the next three in order"
      assert_equal 3, report.ok
      assert_equal [2, 5], report.held.values_at(:before, :after)
    end
  end

  def test_paced_crawl_every_asked_id_spends_one_unit_of_the_one_budget
    Dir.mktmpdir do |dir|
      engine, asked = pc_engine(dir, slice: 3, answers: { "101" => :denied, "103" => pc_empty })
      report = engine.slice!
      assert_equal %w[101 102 103], asked, "refusals burn the budget exactly like yields"
      assert_equal [3, 1], [report.attempted, report.ok]
      expected = Hash.new(0)
      [:denied, pc_empty].each { |status| expected[pc_class(engine, status)] += 1 }
      expected.each { |klass, count| assert_equal count, report.refused.fetch(klass) }
      assert_equal ["101", "104", 3], report.frontier.values_at(:before, :after, :moved)
      assert_equal 3, report.requests, "a yielding slice spends no probe"
      refute_predicate report, :zero_yield?
    end
  end

  def test_paced_crawl_ledgered_ids_are_never_retried
    Dir.mktmpdir do |dir|
      engine, asked = pc_engine(dir, slice: 4, answers: { "101" => :denied, "102" => pc_empty, "103" => :timeout })
      report = engine.slice!
      attempts = engine.spec.timeout_attempts
      assert_equal attempts, asked.count("103"), "a timeout is retried timeout_attempts times, then ledgered"
      assert_equal ["103"], report.stuck
      if pc_empty == :empty
        assert_equal ["101"], pc_ledgered_on_disk(engine, :denied)
        assert_equal ["102"], pc_ledgered_on_disk(engine, :empty)
      else
        assert_equal %w[101 102], pc_ledgered_on_disk(engine, :denied)
      end
      assert_equal ["103"], pc_ledgered_on_disk(engine, :timeout)

      resumed, asked_again = pc_engine(dir, slice: 4)
      resumed.slice!
      assert_equal %w[105 106 107 108], asked_again, "neither a refusal nor a stuck id is ever re-asked"
    end
  end

  def test_paced_crawl_resumes_from_a_kill_mid_slice
    Dir.mktmpdir do |dir|
      engine, = pc_engine(dir, slice: 5, answers: { "101" => :denied, "102" => :denied, "103" => :fatal })
      assert_raises(Nabu::Error) { engine.slice! }
      assert_equal %w[101 102], pc_ledgered_on_disk(engine, :denied),
                   "the ledger holds what the slice learned before it died"

      resumed, asked = pc_engine(dir, slice: 2)
      resumed.slice!
      assert_equal %w[103 104], asked, "the resumed crawl starts at the id that died"
    end
  end

  def test_paced_crawl_re_slicing_an_exhausted_cone_is_idempotent
    Dir.mktmpdir do |dir|
      engine, = pc_engine(dir, slice: 50, answers: { "112" => :denied })
      assert_equal 11, engine.slice!.ok
      ledger = engine.ledger

      again, asked = pc_engine(dir, slice: 50)
      report = again.slice!
      assert_empty asked, "an exhausted cone asks nothing"
      assert_equal :cone_exhausted, report.classification
      assert_equal ledger, again.ledger
      assert_equal [11, 11], report.held.values_at(:before, :after)
      assert(report.lines.any? { |line| line.include?("ZERO-YIELD SLICE [cone-exhausted]") }, report.lines.inspect)
      refute_predicate report, :progressed?
    end
  end

  def test_paced_crawl_an_all_refused_slice_reprobes_a_held_id_and_looks_ahead
    Dir.mktmpdir do |dir|
      paced_crawl_hold!(dir, "101")
      denied = %w[102 103 104 105].to_h { |id| [id, :denied] }
      engine, asked = pc_engine(dir, slice: 4, answers: denied)
      report = engine.slice!
      assert_equal :all_refused, report.classification
      assert_predicate report, :zero_yield?
      assert_predicate report, :progressed?, "a refusal stripe crossed is progress — the frontier moved"
      assert_equal 1, asked.count("101"), "exactly ONE re-probe of the held id"
      assert_equal({ id: "101", status: :ok }, report.reprobe.slice(:id, :status))
      assert_equal [[4, "109"], [7, "112"]], report.lookahead.map { |probe| probe.values_at(:ahead, :id) },
                   "slice × 2^k past the frontier, clamped to the remaining cone"
      assert_equal 4 + 1 + 2, report.requests, "the probes count in the request tally"
      assert_equal 4, report.attempted, "…but never against the slice budget"
      sample = report.samples.first
      assert_equal ["102", :denied, 403], sample.values_at(:id, :status, :http_status)
      assert_equal PC_REFUSAL_BODY, sample[:body_head], "refusal evidence is quoted verbatim"
      text = report.lines.join("\n")
      assert_match(%r{ZERO-YIELD SLICE \[all-refused\]: 4/4 asked refused \(HTTP 403 ×4, uniform\)}, text)
      assert_match(/re-probe of held 101: ok HTTP 200 — upstream alive/, text)
      assert_match(/look-ahead: .* servable text answers 4 id\(s\) past the frontier/, text)
      assert_empty report.stuck
    end
  end

  def test_paced_crawl_a_refused_reprobe_classifies_upstream_refusing
    Dir.mktmpdir do |dir|
      paced_crawl_hold!(dir, "101")
      engine, = pc_engine(dir, slice: 3, default: :denied)
      report = engine.slice!
      assert_equal :upstream_refusing, report.classification
      assert_equal :denied, report.reprobe[:status]
      assert_empty report.lookahead, "no look-ahead into a wholesale block"
      assert_equal 3 + 1, report.requests
      assert(report.lines.any? { |line| line.include?("ZERO-YIELD SLICE [upstream-refusing]") }, report.lines.inspect)
    end
  end

  # -- the block law: a whole-site block never costs pages -----------------
  # A refusal is ledgered at once (a killed slice resumes with what it
  # learned), but when the slice's held-id re-probe is refused too the
  # refusals were the block's, not the pages': the slice hands its trailing
  # run of refusals back (the whole slice when nothing answered), so the
  # next slice asks those pages again.

  def test_paced_crawl_block_law_a_slice_refused_whole_leaves_the_ledger_as_it_stood
    Dir.mktmpdir do |dir|
      first, = pc_engine(dir, slice: 2, answers: { "101" => :denied })
      first.slice!
      before = first.ledger
      assert_equal ["101"], pc_ledgered_on_disk(first, :denied), "a per-page refusal while upstream answers"

      blocked, asked = pc_engine(dir, slice: 3, default: :denied)
      report = blocked.slice!
      assert_equal :upstream_refusing, report.classification
      assert_equal %w[103 104 105 102], asked, "the slice's three asks, then the re-probe of held 102"
      assert_equal before, blocked.ledger, "the ledger stands as it did before the slice"
      assert_equal 3, report.handed_back
      assert_predicate report, :reconciles?
      assert_equal report.remaining[:before], report.remaining[:after], "the handed-back pages are selectable again"
      assert(report.lines.any? { |line| line.include?("3 refusal(s) handed back") }, report.lines.inspect)
      assert_equal 3, pc_ledger_on_disk(blocked).dig(Nabu::PacedCrawl::LAST_SLICE, "handed_back")

      resumed, asked_again = pc_engine(dir, slice: 2)
      resumed.slice!
      assert_equal %w[103 104], asked_again, "the next slice asks the handed-back pages again, in cone order"
    end
  end

  def test_paced_crawl_block_law_a_block_begun_mid_slice_hands_back_its_trailing_run
    Dir.mktmpdir do |dir|
      paced_crawl_hold!(dir, "101")
      engine, asked = pc_engine(dir, slice: 5, answers: { "102" => :ok, "103" => :ok }, default: :denied)
      report = engine.slice!
      assert_equal %w[102 103 104 105 106 101], asked, "the slice ended on refusals: the held id is re-probed"
      assert_equal :upstream_refusing, report.classification, "a block, though the slice yielded first"
      assert_equal 2, report.ok
      assert_equal 3, report.handed_back
      assert(engine.ledger.values.flatten.none? { |id| %w[104 105 106].include?(id) },
             "the trailing run is handed back")
      assert_equal "104", report.frontier[:after]
      assert(report.lines.any? { |line| line.include?("UPSTREAM-REFUSING SLICE") }, report.lines.inspect)
    end
  end

  def test_paced_crawl_block_law_per_page_refusals_while_upstream_answers_stay_ledgered
    Dir.mktmpdir do |dir|
      paced_crawl_hold!(dir, "101")
      answers = { "102" => :denied, "104" => :denied, "105" => :denied }
      engine, asked = pc_engine(dir, slice: 4, answers: answers)
      report = engine.slice!
      assert_equal %w[102 103 104 105 101], asked, "a slice ending on refusals re-probes once"
      assert_equal :yield, report.classification
      assert_equal 0, report.handed_back
      assert_equal %w[102 104 105], pc_ledgered_on_disk(engine, :denied), "the re-probe answered: refusals stand"

      refused_whole, = pc_engine(dir, slice: 2, default: :denied, answers: { "103" => :ok })
      whole = refused_whole.slice!
      assert_equal :all_refused, whole.classification
      assert_equal 0, whole.handed_back
      assert_equal %w[102 104 105 106 107], pc_ledgered_on_disk(refused_whole, :denied),
                   "an all-refused slice whose re-probe answers keeps its refusals"
    end
  end

  def test_paced_crawl_selection_empty_with_ids_remaining_raises
    Dir.mktmpdir do |dir|
      engine, = pc_engine(dir, slice: 3)
      seen = Hash.new(0)
      lying = engine.rewire(held: lambda do |id, original|
        seen[id] += 1
        seen[id] > 1 || original.call(id)
      end)
      assert_raises(Nabu::PacedCrawl::SelectionEmptyError) { lying.slice! }
    end
  end

  def test_paced_crawl_a_frozen_frontier_raises
    Dir.mktmpdir do |dir|
      engine, = pc_engine(dir, slice: 3)
      storing_nothing = engine.rewire(fetch_one: ->(_id, _original) { Nabu::PacedCrawl::Outcome.new(status: :ok) })
      error = assert_raises(Nabu::PacedCrawl::FrozenFrontierError) { storing_nothing.slice! }
      assert_match(/frontier frozen — 3 asked id\(s\) still selectable/, error.message)
    end
  end

  def test_paced_crawl_report_shape_and_the_persisted_last_slice
    Dir.mktmpdir do |dir|
      paced_crawl_hold!(dir, "101")
      engine, = pc_engine(dir, slice: 3)
      report = engine.slice!
      assert_kind_of Nabu::PacedCrawl::Report, report
      assert_predicate report, :reconciles?
      assert_equal 12, report.census
      assert_equal [[1, 4], [11, 8]], [report.held.values_at(:before, :after),
                                       report.remaining.values_at(:before, :after)]
      assert_equal ["102", "105", 3], report.frontier.values_at(:before, :after, :moved)
      name = engine.spec.name
      assert(report.lines.all? { |line| line.start_with?("#{name}: ") }, report.lines.inspect)
      text = report.lines.join("\n")
      assert_match(/census 12 = held 4 \(\+3\) \+ ledgered 0 \(\+0\) \[[^\]]*\] \+ remaining 8 — reconciles/, text)
      assert_match(/frontier 102 → 105 \(advanced 3 of 12 position\(s\)\)/, text)
      assert_match(%r{slice \+3 ok of 3/3 asked}, text)
      assert_match(/3 request\(s\) in .*; ~3 slice\(s\) of 3 to the end of the cone/, text)
      last = pc_ledger_on_disk(engine).fetch(Nabu::PacedCrawl::LAST_SLICE)
      assert_equal %w[yield 3 3], [last["classification"], last["ok"].to_s, last["attempted"].to_s]
      engine_owned = [Nabu::PacedCrawl::LAST_SLICE, Nabu::PacedCrawl::RELEASED]
      assert_equal pc_doc(engine.spec).keys.sort, (pc_ledger_on_disk(engine).keys - engine_owned).sort,
                   "the ledger keeps its codec's shape (flat: one array of ids per class), beside the engine's " \
                   "own last_slice and released sections"
    end
  end

  def test_paced_crawl_a_reconciliation_mismatch_is_loud
    Dir.mktmpdir do |dir|
      paced_crawl_hold!(dir, "101")
      engine, = pc_engine(dir, slice: 1)
      File.write(engine.ledger_path, JSON.generate(pc_doc(engine.spec, pc_class(engine, :denied) => ["101"])))
      report = engine.slice!
      refute_predicate report, :reconciles?
      assert(report.lines.any? { |line| line.include?("RECONCILIATION MISMATCH: census 12") }, report.lines.inspect)
    end
  end

  def test_paced_crawl_diagnose_is_offline_set_arithmetic
    Dir.mktmpdir do |dir|
      engine, = pc_engine(dir, slice: 2, answers: { "101" => :denied })
      engine.slice!
      offline, asked = pc_engine(dir, slice: 2)
      diagnosis = offline.diagnose
      assert_empty asked, "diagnose never asks upstream"
      assert_predicate diagnosis, :reconciles?
      assert_equal [12, 1, 10], [diagnosis.census, diagnosis.held_count, diagnosis.remaining_count]
      assert_equal ["103", 2], [diagnosis.frontier, diagnosis.frontier_position]
      assert_equal "yield", diagnosis.last_slice["classification"]
      text = diagnosis.lines.join("\n")
      assert_match(/census 12 = held 1 \+ ledgered 1 \[[^\]]*\] \+ remaining 10 — reconciles/, text)
      assert_match(/last slice .*: yield, \+1 ok of 2 asked/, text)
    end
  end

  # ── CODEC LAW (runs for every lane; the flat default satisfies it) ──
  #
  # The lane's ledger codec (spec.codec) maps the on-disk document to
  # {class => Set of ids} and back. load∘dump reproduces every class; a
  # section the codec does not own passes through a slice losslessly; an
  # unreadable ledger reads blank.

  PC_FOREIGN_KEY = "pc-conformance-foreign"
  PC_FOREIGN_SECTION = { "a" => %w[1 2], "b" => { "c" => [3] } }.freeze

  def pc_sample_classes(spec)
    spec.class_names.each_with_index.to_h { |klass, index| [klass, Set.new([(101 + index).to_s, "9#{index}"])] }
  end

  def test_paced_crawl_codec_law_load_dump_round_trips
    Dir.mktmpdir do |dir|
      engine, = pc_engine(dir, slice: 1)
      codec = engine.spec.codec
      classes = pc_sample_classes(engine.spec)
      [{}, { PC_FOREIGN_KEY => PC_FOREIGN_SECTION }].each do |raw|
        dumped = JSON.parse(JSON.generate(codec.dump(classes, raw)))
        loaded = codec.load(dumped)
        assert_equal classes, engine.spec.class_names.to_h { |klass| [klass, loaded.fetch(klass, Set.new)] },
                     "load∘dump reproduces every class (raw #{raw.keys.inspect})"
        assert_equal PC_FOREIGN_SECTION, dumped[PC_FOREIGN_KEY] if raw.key?(PC_FOREIGN_KEY)
      end
      assert_equal Set.new, codec.load({}).values.reduce(Set.new, :|), "an empty document loads no ids"
    end
  end

  def test_paced_crawl_codec_law_foreign_sections_survive_a_slice
    Dir.mktmpdir do |dir|
      engine, = pc_engine(dir, slice: 2, answers: { "101" => :denied })
      seed = engine.spec.codec.dump(engine.spec.class_names.to_h { |klass| [klass, Set.new] }, {})
      File.write(engine.ledger_path, JSON.generate(seed.merge(PC_FOREIGN_KEY => PC_FOREIGN_SECTION)))
      engine.slice!
      on_disk = pc_ledger_on_disk(engine)
      assert_equal PC_FOREIGN_SECTION, on_disk[PC_FOREIGN_KEY], "a section the codec does not own survives"
      assert on_disk.key?(Nabu::PacedCrawl::LAST_SLICE), "the engine keeps last_slice at the top level"
      assert_equal ["101"], engine.ledger.fetch(pc_class(engine, :denied))
    end
  end

  def test_paced_crawl_codec_law_an_unreadable_ledger_reads_blank
    ["not json {", "[1, 2]", "\"a string\""].each do |garbage|
      Dir.mktmpdir do |dir|
        engine, = pc_engine(dir, slice: 1)
        File.write(engine.ledger_path, garbage)
        assert(engine.ledger.values.all?(&:empty?), "#{garbage.inspect} reads blank")
        assert_nil engine.last_slice
        engine.slice!
        assert_kind_of Hash, pc_ledger_on_disk(engine), "the next write is a valid document again"
      end
    end
  end

  # ── OUTAGE LAW (opt-in: a lane declaring outage_statuses) ──
  #
  # An answer whose status is an outage status is STAGED: it commits only
  # when a later id answers otherwise; outage_run consecutive staged
  # answers abort the slice with the run dropped unledgered; a kill
  # mid-stage loses only the staged items. A lane without outage_statuses
  # passes these trivially (never a skip — skips fail on the owner's box).

  # [outage script symbol, run length, a non-outage terminal symbol or :ok]
  # for this lane, or nil when it declares no breaker.
  def pc_outage_lane(dir)
    lane = pc_engine(dir, slice: 1).first.spec
    return nil if lane.outage_statuses.empty?

    other = (lane.classes.keys - lane.outage_statuses).first || :ok
    [lane.outage_statuses.first, lane.outage_run, other]
  end

  def pc_outage_ids(count) = (101...(101 + count)).map(&:to_s)

  # The lane's ledger as it stands on disk right now, read through the
  # lane's codec ({class => Set}; blank before the first write).
  def pc_ledger_now(engine)
    return {} unless File.file?(engine.ledger_path)

    engine.spec.codec.load(pc_ledger_on_disk(engine).except(Nabu::PacedCrawl::LAST_SLICE))
  end

  def pc_ledgered?(ledger, id) = ledger.values.any? { |ids| ids.include?(id) }

  def test_paced_crawl_outage_law_staged_failures_commit_when_upstream_answers
    Dir.mktmpdir do |dir|
      outage, run, = pc_outage_lane(dir)
      next unless outage

      ids = pc_outage_ids(run + 3)
      staged = ids.first(run - 1)
      recovery = ids[run - 1]
      on_disk_at_recovery = nil
      engine = nil
      engine = paced_crawl_engine(dir: dir, ids: ids, slice: run + 1, script: lambda do |id|
        on_disk_at_recovery ||= pc_ledger_now(engine) if id == recovery
        staged.include?(id) ? outage : :ok
      end)
      report = engine.slice!
      assert(staged.none? { |id| pc_ledgered?(on_disk_at_recovery, id) }, "staged answers wait off the ledger")
      assert_equal staged, pc_ledger_now(engine).fetch(pc_class(engine, outage)).to_a.sort & staged,
                   "upstream answering #{recovery} commits the staged run"
      assert_equal staged.size, report.refused.fetch(pc_class(engine, outage))
    end
  end

  def test_paced_crawl_outage_law_a_run_aborts_with_nothing_ledgered_from_it
    Dir.mktmpdir do |dir|
      outage, run, other = pc_outage_lane(dir)
      next unless outage

      pre = run > 1 ? [outage, :ok, other] : [:ok, other]
      ids = pc_outage_ids(pre.size + run + 4)
      plan = ids.each_with_index.to_h { |id, index| [id, pre[index] || (index < pre.size + run ? outage : :ok)] }
      the_run = ids[pre.size, run]
      asked, script = pc_upstream(plan)
      engine = paced_crawl_engine(dir: dir, ids: ids, slice: ids.size, script: script)
      report = engine.slice!
      assert_equal :outage_abort, report.classification
      assert_equal ids.first(pre.size + run), asked.uniq, "the run's last failure ends the slice"
      assert_equal the_run, report.outage[:ids]
      ledger = pc_ledger_now(engine)
      assert(the_run.none? { |id| pc_ledgered?(ledger, id) }, "nothing from the run is ledgered")
      assert pc_ledgered?(ledger, ids[0]), "a run committed before the outage stays" if run > 1
      assert pc_ledgered?(ledger, ids[pre.size - 1]), "the pre-run refusal stays" unless other == :ok
      assert(report.lines.any? { |line| line.include?("OUTAGE ABORT") }, report.lines.inspect)

      resumed, = pc_engine(dir, slice: 1, ids: ids)
      resumed_report = resumed.slice!
      assert_equal the_run.first, resumed_report.frontier[:before], "the next slice re-asks the run"
    end
  end

  def test_paced_crawl_outage_law_a_kill_mid_stage_loses_only_the_staged_items
    Dir.mktmpdir do |dir|
      outage, run, other = pc_outage_lane(dir)
      next unless outage && run > 1

      ids = pc_outage_ids(6)
      engine = paced_crawl_engine(dir: dir, ids: ids, slice: 6,
                                  script: ->(id) { { "101" => other, "102" => outage, "103" => :fatal }[id] || :ok })
      assert_raises(Nabu::Error) { engine.slice! }
      ledger = pc_ledger_now(engine)
      refute pc_ledgered?(ledger, "102"), "the staged item is lost with the kill"
      assert pc_ledgered?(ledger, "101"), "the committed refusal before it stays" unless other == :ok
      resumed, asked = pc_engine(dir, slice: 1, ids: ids)
      resumed.slice!
      assert_equal %w[102], asked.uniq
    end
  end

  def test_paced_crawl_lane_declares_its_schedule
    Dir.mktmpdir do |dir|
      engine, = pc_engine(dir, slice: 1)
      schedule = engine.spec.schedule
      assert_kind_of Nabu::PacedCrawl::Schedule, schedule
      refute_nil schedule.cadence
      assert_operator schedule.slices_per_phase, :>=, 1
      assert_operator schedule.stop_after_zero_slices, :>=, 1
    end
  end
end
