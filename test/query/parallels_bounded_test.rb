# frozen_string_literal: true

require "test_helper"

module Query
  # Nabu::Query::ParallelsBounded — the interactive parallels engine with
  # its bounds: a passage of up to Limits#full_compare_runs distinct
  # four-word runs is compared in full, exactly as Query::Parallels does;
  # a longer one has its rarest runs looked up first, at most
  # Limits#max_runs of them, stopping early once enough strong parallels
  # are found or the time allowed runs out — and the answer says so.
  # The lemma echoes rank their candidates in batches, best first, and stop
  # as soon as the page is settled (the same answer as the whole list);
  # past a row budget only the rarest words are compared, said likewise.
  class ParallelsBoundedTest < Minitest::Test
    include StoreTestDB

    Bounded = Nabu::Query::ParallelsBounded

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      @open = Nabu::Store::Source.create(slug: "open", name: "Open", adapter_class: "TestAdapter",
                                         license_class: "open")
      @sequence = 0
    end

    def teardown
      @fulltext.disconnect
    end

    def make_document(urn:, title: "Doc")
      Nabu::Store::Document.create(source_id: @open.id, urn: urn, title: title, language: "lat",
                                   content_sha256: "x", revision: 1)
    end

    def make_passage(document, urn:, text:, lemmas: [])
      tokens = lemmas.map { |lemma, form| { "lemma" => lemma, "form" => form } }
      @sequence += 1
      Nabu::Store::Passage.create(
        document_id: document.id, urn: urn, sequence: @sequence, language: "lat",
        text: text, text_normalized: Nabu::Normalize.search_form(text, language: "lat"),
        annotations_json: JSON.generate({ "tokens" => tokens }),
        content_sha_raw: "x", revision: 1
      )
    end

    def passage(urn, text, lemmas: [])
      make_passage(make_document(urn: urn.sub(/:[^:]+\z/, ""), title: urn), urn: urn, text: text, lemmas: lemmas)
    end

    def rebuild!
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
    end

    def limits(**changes)
      Bounded::LIMITS.with(**changes)
    end

    def bounded(clock: nil, **changes)
      Bounded.new(catalog: @catalog, fulltext: @fulltext, limits: limits(**changes), clock: clock)
    end

    def plain
      Nabu::Query::Parallels.new(catalog: @catalog, fulltext: @fulltext)
    end

    # A clock that moves +step+ seconds at every reading.
    def ticking(step)
      now = 0.0
      -> { now += step }
    end

    # Twelve distinct words a passage repeats nowhere else: nine runs.
    WORDS = %w[alpha bravo carina delta echo foxtrot gemma hotel india iuliet kilo lima].freeze

    def anchor_text = WORDS.join(" ")

    # -- a short passage: the same answer as the unbounded engine ------------------------

    def test_a_short_passage_gets_the_unbounded_answer_and_says_it_compared_everything
      passage("urn:a:anchor:1", anchor_text)
      passage("urn:q:one:1", "dixit #{WORDS.first(6).join(' ')} et cetera")
      passage("urn:q:two:1", "#{WORDS.last(5).join(' ')} nihil")
      rebuild!

      expected = plain.run("urn:a:anchor:1")
      result = bounded.run("urn:a:anchor:1")
      assert_equal expected.hits, result.hits
      assert_equal expected.gram_count, result.gram_count
      coverage = result.coverage
      assert_equal 9, coverage.runs_total
      assert_equal 9, coverage.runs_compared
      refute_predicate coverage, :partial?
      assert_nil coverage.sentence
    end

    # -- a long passage: the rarest runs first, at most max_runs ---------------------------

    # The anchor's first half is common wording (every run of it held in
    # many filler passages), its second half rare: with room for four runs
    # only, the four looked up are rare ones, so the passage quoting the
    # rare half is found and the answer says what was compared.
    def test_a_long_passage_looks_up_its_rarest_runs_first_and_says_how_many
      common = %w[et in est non cum ad sed]
      text = "#{common.join(' ')} #{WORDS.join(' ')}"
      passage("urn:a:anchor:1", text)
      8.times { |i| passage("urn:f:filler#{i}:1", "#{common.join(' ')} filler#{i}") }
      passage("urn:q:rare:1", "dixit #{WORDS.join(' ')}")
      rebuild!

      result = bounded(full_compare_runs: 4, max_runs: 4).run("urn:a:anchor:1")
      coverage = result.coverage
      assert_equal 16, coverage.runs_total
      assert_equal 4, coverage.runs_compared
      assert_equal :cap, coverage.runs_stopped
      assert_predicate coverage, :partial?
      assert_equal ["urn:q:rare:1"], result.hits.map(&:urn)
      assert_equal "compared the 4 rarest of 16 four-word runs", coverage.sentence
    end

    def test_the_time_allowed_stops_the_lookups_and_the_answer_says_so
      passage("urn:a:anchor:1", anchor_text)
      passage("urn:q:one:1", "dixit #{anchor_text}")
      rebuild!

      # Every clock reading moves one second; the lookups get two.
      result = bounded(clock: ticking(1.0), run_budget: 2.0).run("urn:a:anchor:1")
      coverage = result.coverage
      assert_equal :budget, coverage.runs_stopped
      assert_operator coverage.runs_compared, :<, coverage.runs_total
      assert_operator coverage.runs_compared, :>=, 1
      assert_match(/\Acompared \d+ of 9 four-word runs: the time allowed ran out\z/, coverage.sentence)
      assert_equal ["urn:q:one:1"], result.hits.map(&:urn)
    end

    def test_a_long_passage_stops_once_enough_strong_parallels_are_found
      passage("urn:a:anchor:1", anchor_text)
      3.times { |i| passage("urn:q:copy#{i}:1", "dixit #{anchor_text}") }
      rebuild!

      result = bounded(full_compare_runs: 2, max_runs: 9, strong_runs: 2).run("urn:a:anchor:1", limit: 3)
      coverage = result.coverage
      assert_equal :enough, coverage.runs_stopped
      assert_equal 2, coverage.runs_compared
      assert_equal 3, result.hits.size
      assert_equal "compared the 2 rarest of 9 four-word runs: enough close parallels were found", coverage.sentence
    end

    # -- the other matching passages of a hit's document ----------------------------------

    # A document matching in two places keeps its best passage as the hit
    # and names the other under `also`: its urn, its run count and the
    # shared words — Luke 22:30 under Luke 18:29 for Matthew 19:28.
    def test_a_hit_names_its_documents_other_matching_passages
      passage("urn:a:anchor:1", anchor_text)
      document = make_document(urn: "urn:q:luke", title: "Luke")
      make_passage(document, urn: "urn:q:luke:18.29", text: "dixit #{WORDS.first(7).join(' ')} nihil")
      make_passage(document, urn: "urn:q:luke:22.30", text: "et #{WORDS.last(5).join(' ')} et")
      make_passage(document, urn: "urn:q:luke:1.1", text: "nihil commune")
      passage("urn:q:single:1", "dixit #{WORDS.first(5).join(' ')}")
      rebuild!

      result = bounded.run("urn:a:anchor:1")
      assert_equal %w[urn:q:luke:18.29 urn:q:single:1], result.hits.map(&:urn)
      also = result.also.fetch("urn:q:luke:18.29")
      assert_equal ["urn:q:luke:22.30"], also.map(&:urn)
      assert_equal 2, also.first.runs
      assert_equal WORDS.last(5).join(" "), also.first.words
      refute result.also.key?("urn:q:single:1"), "a document matching once names nothing more"
    end

    # -- the lemma echoes -------------------------------------------------------------------

    def echo_rig
      # Lemmas as written in capitals: the page shows them so, the
      # folded form only finds them.
      lemmas = [%w[Aquila aquilae], %w[Columba columbae], %w[Lupus lupi], %w[Ursus ursi]]
      passage("urn:a:anchor:1", "aquilae columbae lupi ursi", lemmas: lemmas)
      # Echo candidates sharing two, three or four of the rare lemmas, in
      # many documents — more than one batch of candidates.
      12.times do |i|
        shared = lemmas.first(2 + (i % 3))
        passage("urn:e:echo#{i}:1", shared.map(&:last).join(" "), lemmas: shared)
      end
      rebuild!
    end

    def test_batched_echo_ranking_gives_the_whole_lists_answer
      echo_rig
      expected = plain.run("urn:a:anchor:1", limit: 5).lemma_echoes
      result = bounded(echo_batch: 2).run("urn:a:anchor:1", limit: 5)
      assert_equal expected, result.lemma_echoes
      assert_equal 5, result.lemma_echoes.size
      assert_includes result.lemma_echoes.first.shared_lemmas, "Aquila"
      assert_equal 4, result.coverage.lemmas_total
      assert_equal 4, result.coverage.lemmas_compared
      refute_predicate result.coverage, :partial?
    end

    def test_past_the_row_budget_only_the_rarest_words_are_compared_and_said
      echo_rig
      result = bounded(echo_rows: 1).run("urn:a:anchor:1", limit: 5)
      coverage = result.coverage
      assert_equal 4, coverage.lemmas_total
      assert_equal 2, coverage.lemmas_compared
      assert_predicate coverage, :partial?
      assert_equal "shared rare words: compared the 2 rarest of 4", coverage.sentence
    end

    # -- explain, bounded -------------------------------------------------------------------

    def test_explain_marks_the_runs_not_looked_up
      common = %w[et in est non cum ad sed]
      passage("urn:a:anchor:1", "#{common.join(' ')} #{WORDS.join(' ')}")
      8.times { |i| passage("urn:f:filler#{i}:1", "#{common.join(' ')} filler#{i}") }
      passage("urn:q:rare:1", "dixit #{WORDS.join(' ')}")
      rebuild!

      engine = Nabu::Query::ParallelsBoundedExplain.new(catalog: @catalog, fulltext: @fulltext,
                                                        limits: limits(full_compare_runs: 4, max_runs: 4))
      hit = engine.run("urn:a:anchor:1").hits.first
      statuses = hit.contributions.map(&:status)
      assert_includes statuses, "not_compared"
      assert_includes statuses, "shared"
      assert_in_delta hit.score, hit.contributions.sum(&:contribution), 1e-9
    end
  end
end
