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
                  reference: K::Side.new(language: "grc", century: 2, source: nil), **)
      K.new(catalog: @catalog).run(target: target, reference: reference, **)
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
      assert_equal %w[ιατροσ πολισ], reverse.rows.map(&:key).sort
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

    def test_states_for_an_unbuilt_rollup_and_an_empty_subcorpus
      assert_equal :unbuilt, run_query.status
      seed
      empty = run_query(reference: K::Side.new(language: "grc", century: 7, source: nil))
      assert_equal [:empty, "grc · 7th c. CE"], [empty.status, empty.detail]
    end
  end
end
