# frozen_string_literal: true

require "test_helper"

module Query
  # Nabu::Query::Keywords: the lemmas marking subcorpus A off from B, from
  # the precompiled lemma rollup and its denominators alone.
  class KeywordsTest < Minitest::Test
    include StoreTestDB

    K = Nabu::Query::Keywords

    def setup
      @catalog = store_test_db
      @attic = Nabu::Store::Source.create(slug: "attic", name: "a", adapter_class: "X", license_class: "open")
      @later = Nabu::Store::Source.create(slug: "later", name: "l", adapter_class: "X", license_class: "open")
    end

    def cell(lemma, century, count, source: @attic, language: "grc", grade: "silver", tokens: nil)
      @catalog[:lemma_rollup].insert(lemma: lemma, language: language, century: century, basis: "composition",
                                     grade: grade, source_id: source.id, occurrences: count, documents: 1,
                                     tokens: tokens)
    end

    def words(century, count, source: @attic, language: "grc", grade: "silver", tokens: nil)
      @catalog[:lemma_denominators].insert(language: language, century: century, basis: "composition",
                                           grade: grade, source_id: source.id, attestations: count, tokens: tokens)
    end

    # 4th c. BCE: 1,000 words, δικαστής 40 and πόλις 30 and καί 100;
    # 2nd c. CE: 4,000 words, δικαστής 4, πόλις 200, καί 400, ἰατρός 50.
    def seed
      { "δικαστησ" => 40, "πολισ" => 30, "και" => 100, "σπανιοσ" => 3, "·" => 90 }.each { |l, n| cell(l, -4, n) }
      { "δικαστησ" => 4, "πολισ" => 200, "και" => 400, "ιατροσ" => 50 }.each { |l, n| cell(l, 2, n, source: @later) }
      words(-4, 1_000)
      words(2, 4_000, source: @later)
    end

    def run_query(target: K::Side.new(language: "grc", century: -4, source: nil),
                  reference: K::Side.new(language: "grc", century: 2, source: nil), floor: K::STRATUM_FLOOR,
                  classes: nil, **)
      K.new(catalog: @catalog, stratum_floor: floor, word_classes: classes)
       .run(target: target, reference: reference, **)
    end

    def test_keywords_of_a_against_b_ranked_by_log_likelihood
      seed
      result = run_query
      assert_equal :ok, result.status
      assert_equal [1_000, 4_000, :attestations], [result.size_a, result.size_b, result.unit]
      assert_equal %w[δικαστησ], result.rows.map(&:key),
                   "πόλις and καί are no commoner in A per word; σπάνιος is under the floor; · is no word"
      row = result.rows.first
      assert_equal [40, 4], [row.count_a, row.count_b]
      assert_in_delta K.log_likelihood(40, 4, 1_000, 4_000), row.g2, 1e-9
      assert_in_delta Math.log2((40 / 1_000.0) / (4 / 4_000.0)), row.log_ratio, 1e-9
    end

    def test_the_measures_match_the_published_formulas
      # a=40 b=4 c=1000 d=4000: E1 = 1000·44/5000 = 8.8, E2 = 35.2
      expected = 2 * ((40 * Math.log(40 / 8.8)) + (4 * Math.log(4 / 35.2)))
      assert_in_delta expected, K.log_likelihood(40, 4, 1_000, 4_000), 1e-9
      assert_in_delta Math.log2((10 / 100.0) / (0.5 / 100.0)), K.log_ratio(10, 0, 100, 100), 1e-9,
                      "a zero count is 0.5 in the log ratio"
    end

    def test_min_and_the_reverse_direction
      seed
      assert_equal %w[δικαστησ σπανιοσ], run_query(min: 1).rows.map(&:key)
      reverse = run_query(target: K::Side.new(language: "grc", century: 2, source: nil),
                          reference: K::Side.new(language: "grc", century: -4, source: nil))
      assert_equal %w[ιατροσ], reverse.rows.map(&:key),
                   "πόλις is commoner in the 2nd c. but not twice as common: under the log-ratio floor"
      floorless = run_query(target: reverse.a, reference: reverse.b, min_ratio: 0)
      assert_equal %w[ιατροσ πολισ], floorless.rows.map(&:key).sort
    end

    def test_a_source_and_a_language_name_a_subcorpus
      seed
      cell("δικαστησ", nil, 10, language: "lat")
      words(nil, 100, language: "lat")
      by_source = run_query(target: K::Side.new(language: "grc", century: nil, source: "attic"),
                            reference: K::Side.new(language: "grc", century: nil, source: "later"))
      assert_equal %w[δικαστησ], by_source.rows.map(&:key)
      assert_equal "grc · 4th c. BCE", K::Side.new(language: "grc", century: -4, source: nil).label
      unknown = run_query(reference: K::Side.new(language: "grc", century: nil, source: "nowhere"))
      assert_equal [:unknown_source, "nowhere"], [unknown.status, unknown.detail]
    end

    def test_token_counts_are_the_unit_once_every_cell_has_them
      { "δικαστησ" => 40, "και" => 100 }.each { |l, n| cell(l, -4, n, tokens: n * 2) }
      { "δικαστησ" => 4, "και" => 400 }.each { |l, n| cell(l, 2, n, tokens: n * 2) }
      words(-4, 1_000, tokens: 2_000)
      words(2, 4_000, tokens: 8_000)
      result = run_query
      assert_equal [:tokens, 2_000, 8_000], [result.unit, result.size_a, result.size_b]
      assert_equal 80, result.rows.first.count_a
    end

    # A page reads the full sample for each spelling; a long list reads
    # fewer rows per spelling, so the whole list stays a bounded read.
    def test_a_long_list_reads_fewer_index_rows_per_spelling
      assert_equal 200, Nabu::Query::Keywords.spelling_sample(20)
      assert_equal 200, Nabu::Query::Keywords.spelling_sample(100)
      assert_equal 40, Nabu::Query::Keywords.spelling_sample(500)
      assert_equal 20, Nabu::Query::Keywords.spelling_sample(1000)
      assert_equal 20, Nabu::Query::Keywords.spelling_sample(5000)
      assert_equal 200, Nabu::Query::Keywords.spelling_sample(0)
    end

    # Two lemmatizers: X spells the particle ἠέ, Y spells it ἤ; X holds half
    # of A but a tenth of B. Pooled, ἠέ would read five times commoner in A;
    # compared like for like (B re-weighted to A's mix) it is not, while
    # Ἀθηναῖος, commoner in A in both lemmatizers' text, stays a keyword.
    def test_lemmatizers_are_compared_like_for_like
      x = Nabu::Store::Source.create(slug: "x", name: "x", adapter_class: "X", license_class: "open")
      y = Nabu::Store::Source.create(slug: "y", name: "y", adapter_class: "X", license_class: "open")
      { x => [1_000, 1_000], y => [1_000, 9_000] }.each do |source, (size_a, size_b)|
        words(-4, size_a, source: source)
        words(2, size_b, source: source)
        cell("αθηναιοσ", -4, 30, source: source)
        cell("αθηναιοσ", 2, size_b / 100, source: source)
      end
      cell("ηε", -4, 100, source: x)
      cell("ηε", 2, 100, source: x)
      cell("η", -4, 100, source: y)
      cell("η", 2, 900, source: y)
      result = run_query(floor: 1_000)
      assert_equal %w[αθηναιοσ], result.rows.map(&:key)
      assert_equal ["x silver", "y silver"], result.reading.strata
      assert_in_delta Math.log2(0.03 / 0.01), result.rows.first.log_ratio, 1e-9
      whole = run_query(floor: 5_000)
      assert_nil whole.reading.strata, "no stratum holds the floor on both sides: compared whole"
      assert_includes whole.rows.map(&:key), "ηε", "pooled, the spelling ranks on the mix alone"
    end

    # A one-letter lemma (a numeral, a letter) is closed class by its form;
    # a part of speech, where one is held, leaves out the rest; --all-words
    # keeps every lemma.
    def test_closed_class_words_are_left_out_unless_all_words
      seed
      cell("β", -4, 50)
      cell("ου", -4, 60)
      classes = Object.new
      def classes.held?(language) = language == "grc"
      def classes.closed?(_language, key) = key == "ου"
      result = run_query(classes: classes)
      assert_equal %w[δικαστησ], result.rows.map(&:key)
      assert_equal [2, true], [result.reading.closed, result.reading.classes]
      every = run_query(classes: classes, all_words: true)
      assert_equal %w[ου β δικαστησ].sort, every.rows.map(&:key).sort
      assert_equal 0, every.reading.closed
      refute run_query.reading.classes, "no part of speech held: said so"
    end

    def test_states_for_an_unbuilt_rollup_and_an_empty_subcorpus
      assert_equal :unbuilt, run_query.status
      seed
      empty = run_query(reference: K::Side.new(language: "grc", century: 7, source: nil))
      assert_equal [:empty, "grc · 7th c. CE"], [empty.status, empty.detail]
    end
  end
end
