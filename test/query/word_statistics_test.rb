# frozen_string_literal: true

require "test_helper"

module Query
  # The word commands' counts and measures (Query::Association,
  # WordScope, WordCollocates, WordKeywords, WordFreq) on a fixture whose
  # every score is worked by hand below. A fresh catalogue, a separate
  # full-text index and the real Indexer, so the tokens are the index's.
  class WordStatisticsTest < Minitest::Test
    include StoreTestDB

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      @sequence = 0
      @scopes = []
    end

    def teardown
      @scopes.each(&:close)
      @fulltext.disconnect
    end

    def document(slug, urn)
      source = Nabu::Store::Source.find(slug: slug) ||
               Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: "TestAdapter", license_class: "open")
      Nabu::Store::Document.create(source_id: source.id, urn: urn, title: urn, language: "lat", content_sha256: urn,
                                   revision: 1)
    end

    def passage(doc, text)
      @sequence += 1
      Nabu::Store::Passage.create(document_id: doc.id, urn: "#{doc.urn}:#{@sequence}", sequence: @sequence,
                                  language: "lat", text: text,
                                  text_normalized: Nabu::Normalize.search_form(text, language: "lat"),
                                  content_sha_raw: "x", revision: 1)
    end

    # Source one: "rex magnus et pater", "rex magnus"; source two:
    # "magnus mons", "et et et". Eleven words; rex twice.
    def seed
      one = document("one", "urn:d:one")
      passage(one, "Rex magnus et pater")
      passage(one, "rex magnus")
      two = document("two", "urn:d:two")
      passage(two, "magnus mons")
      passage(two, "et et et")
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
    end

    def scope(**)
      Nabu::Query::WordScope.new(catalog: @catalog, fulltext: @fulltext, **).tap { |made| @scopes << made }
    end

    # Hand computation, f_xy = 6, f_x = 10, f_y = 20, n = 100:
    # logDice 14 + log2(12/30) = 12.678072; MI log2(600/200) = log2 3;
    # G²: O11 6 (E 2) 6·ln 3 = 6.591674, O12 4 (E 8) −2.772589, O21 14
    # (E 18) −3.518402, O22 76 (E 72) 4.109105 → 2 × 4.409788 = 8.819584.
    def test_collocation_measures_by_hand
      measures = Nabu::Query::Association
      assert_in_delta 12.678072, measures.log_dice(6, 10, 20), 1e-6
      assert_in_delta Math.log2(3), measures.mutual_information(6, 10, 20, 100), 1e-9
      by_hand = 2 * ((6 * Math.log(3)) + (4 * Math.log(0.5)) + (14 * Math.log(14.0 / 18)) + (76 * Math.log(76.0 / 72)))
      assert_in_delta 8.819584, by_hand, 1e-6
      assert_in_delta by_hand, measures.collocation_log_likelihood(6, 10, 20, 100), 1e-9
      assert_operator measures.collocation_log_likelihood(1, 10, 20, 100), :negative?
    end

    # a = 50, b = 10, c = 10,000, d = 20,000: E1 20, E2 40,
    # G² = 2(50 ln 2.5 + 10 ln 0.25) = 63.903186; log ratio log2 10.
    def test_keyness_measures_by_hand
      measures = Nabu::Query::Association
      assert_in_delta 63.903186, measures.keyness_log_likelihood(50, 10, 10_000, 20_000), 1e-5
      assert_in_delta Math.log2(10), measures.log_ratio(50, 10, 10_000, 20_000), 1e-9
      assert_in_delta 1.0, measures.log_ratio(0, 1, 10, 40), 1e-9
    end

    def test_scope_counts_in_index_tokens
      seed
      language = scope(lang: "lat")
      assert_equal 4, language.passage_count.value
      assert_equal Nabu::Query::WordScope::Count.new(value: 11, exact: true), language.size
      assert_equal "rex", language.fold("Rex")
      assert_equal 3, language.term_ids("magnus").size
      assert_equal 4, language.term_count("et").value
      assert_equal 1, scope(lang: "lat", source: "one").term_count("et").value
      assert_equal 3, scope(document: "urn:d:two").term_count("et").value
    end

    # rex (f_x 2) in an eleven-word scope: magnus f_xy 2, f_y 3 → logDice
    # 14 + log2(4/5) = 13.678072; pater 1 of 1 → 14 + log2(2/3) =
    # 13.415037; et 1 of 4 → 14 + log2(2/6) = 12.415037.
    def test_collocates_rank_by_log_dice
      seed
      result = Nabu::Query::WordCollocates.new(scope: scope(lang: "lat")).run("rex", min: 1)
      assert_equal :ok, result.status
      assert_equal [2, 2, 11], [result.node_passages, result.node_count.value, result.size.value]
      refute_predicate result, :sampled?
      assert_equal %w[magnus pater et], result.rows.map(&:word)
      assert_equal [2, 2, 3], result.rows.first.to_h.values_at(:together, :passages, :total)
      assert_in_delta 13.678072, result.rows[0].score, 1e-6
      assert_in_delta 13.415037, result.rows[1].score, 1e-6
      assert_in_delta 12.415037, result.rows[2].score, 1e-6
      assert(result.rows.all?(&:total_exact))
    end

    # magnus with rex, n = 11: MI log2(2·11/(2·3)) = 1.874469; G² cells
    # O11 2 (E 6/11) 2.598571, O21 1 (E 27/11) −0.897942, O22 8 (E 72/11)
    # 1.605365 → 2 × 3.305994 = 6.611988.
    def test_collocates_other_measures
      seed
      collocates = Nabu::Query::WordCollocates.new(scope: scope(lang: "lat"))
      mi = collocates.run("rex", min: 1, measure: "mi").rows.find { |row| row.word == "magnus" }
      assert_in_delta 1.874469, mi.score, 1e-6
      ll = collocates.run("rex", min: 1, measure: "ll").rows.find { |row| row.word == "magnus" }
      assert_in_delta 6.611988, ll.score, 1e-5
      assert_raises(Nabu::Error) { collocates.run("rex", measure: "z") }
    end

    def test_collocates_window_sides_and_sampling
      seed
      right = Nabu::Query::WordCollocates.new(scope: scope(lang: "lat")).run("rex", left: 0, right: 1, min: 1)
      assert_equal %w[magnus], right.rows.map(&:word)
      sampled = Nabu::Query::WordCollocates.new(scope: scope(lang: "lat"), cap: 1).run("rex", min: 1, seed: 7)
      assert_predicate sampled, :sampled?
      assert_equal [2, 1, 7], [sampled.node_passages, sampled.read_passages, sampled.seed]
      assert_equal :unattested, Nabu::Query::WordCollocates.new(scope: scope(lang: "lat")).run("mare").status
    end

    # A scope read through a one-passage sample: every total an estimate
    # until --exact counts the shown rows (magnus 3, exact).
    def test_collocates_estimate_totals_until_exact
      seed
      sampled = Nabu::Query::WordCollocates.new(scope: scope(lang: "lat"), scope_sample: 1)
      estimated = sampled.run("rex", min: 1)
      assert_operator estimated.estimated, :positive?
      exact = sampled.run("rex", min: 1, exact: true)
      assert_equal 0, exact.estimated
      refute exact.exact_cut
      assert_equal 3, exact.rows.find { |row| row.word == "magnus" }.total
    end

    # A = source one (rex 2, magnus 2, et 1, pater 1; 6 words),
    # B = source two (magnus 1, mons 1, et 3; 5 words). rex a 2, b 0:
    # E1 = 2·6/11, E2 = 2·5/11; G² = 2·2·ln(11/6) = 2.424543; log ratio
    # log2((2/6)/(0.5/5)) = log2(10/3) = 1.736966.
    def test_keywords_of_one_source_against_another
      seed
      result = Nabu::Query::WordKeywords.new.run(target: scope(source: "one"), reference: scope(source: "two"), min: 1)
      assert_equal :ok, result.status
      assert_equal [6, 5], [result.a.words_read, result.b.words_read]
      assert(result.a.whole && result.b.whole)
      rex = result.rows.find { |row| row.word == "rex" }
      assert_in_delta 4 * Math.log(11.0 / 6), rex.log_likelihood, 1e-9
      assert_in_delta 1.736966, rex.log_ratio, 1e-6
      assert_in_delta 333_333.33, rex.rate_a, 0.01
      refute(result.rows.any? { |row| row.word == "et" }, "et is commoner in B")
    end

    def test_frequency_list_of_a_document
      seed
      result = Nabu::Query::WordFreq.new.words(scope(document: "urn:d:two"))
      assert_equal([%w[et 3], %w[magnus 1], %w[mons 1]], result.rows.map { |row| [row.word, row.count.to_s] })
      assert_in_delta 600_000.0, result.rows.first.per_million, 1e-6
      assert(result.whole && result.size.exact)
    end
  end
end
