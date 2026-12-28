# frozen_string_literal: true

require "test_helper"
require "json"

module Store
  # Nabu::Store::LemmaFrequencies (P42-1): the corpus lemma-frequency table —
  # gold/silver/equivalence passage counts per (lemma_folded, language, tier),
  # derived from passage_lemmas and living beside it in fulltext.sqlite3. The
  # write-time census that vocab's log-odds denominator and etym's attestation
  # counts read instead of re-aggregating the whole lemma index per query.
  #
  # Same rig as IndexerTest: a fresh in-memory catalog, a separate in-memory
  # fulltext, the real Indexer building passage_lemmas so the derivation runs
  # the true fold → count path. The wholesale-vs-incremental equivalence is
  # the load-bearing test (the SourceStats precedent): a source re-synced
  # through refresh_source! must leave the freq table byte-identical to a full
  # rebuild of the same catalog.
  class LemmaFrequenciesTest < Minitest::Test
    include StoreTestDB
    include BuilderWriteLaw

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      @source = Nabu::Store::Source.create(
        slug: "proiel", name: "PROIEL", adapter_class: "TestAdapter", license_class: "open"
      )
      @silver = Nabu::Store::Source.create(
        slug: "auto", name: "Auto", adapter_class: "TestAdapter", license_class: "open"
      )
    end

    def teardown
      @fulltext.disconnect
    end

    # -- helpers -------------------------------------------------------------

    def make_document(urn:, source: @source, language: "lat", withdrawn: false)
      Nabu::Store::Document.create(
        source_id: source.id, urn: urn, title: "T", language: language,
        content_sha256: "x", revision: 1, withdrawn: withdrawn
      )
    end

    def make_passage(document, urn:, sequence:, language: "lat", lemmas: [], withdrawn: false)
      tokens = lemmas.map { |lemma| { "lemma" => lemma, "form" => lemma } }
      Nabu::Store::Passage.create(
        document_id: document.id, urn: urn, sequence: sequence, language: language,
        text: lemmas.join(" "), text_normalized: lemmas.join(" "),
        annotations_json: JSON.generate({ "tokens" => tokens }),
        content_sha_raw: "x#{urn}#{lemmas.join}", revision: 1, withdrawn: withdrawn
      )
    end

    def rebuild!(lemma_tiers: { "auto" => "silver" })
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext, lemma_tiers: lemma_tiers)
    end

    def freq_rows
      @fulltext[Nabu::Store::LemmaFrequencies::TABLE]
        .order(:lemma_folded, :language, :tier)
        .select(:lemma_folded, :language, :tier, :passage_count).all
    end

    def seed_two_docs
      d1 = make_document(urn: "urn:d1", language: "lat")
      make_passage(d1, urn: "urn:d1:1", sequence: 0, lemmas: %w[sum et sum])
      make_passage(d1, urn: "urn:d1:2", sequence: 1, lemmas: %w[hostis sum])
      d2 = make_document(urn: "urn:d2", source: @silver, language: "grc")
      make_passage(d2, urn: "urn:d2:1", sequence: 0, language: "grc", lemmas: %w[λογος])
    end

    # -- derivation ----------------------------------------------------------

    def test_rebuild_derives_one_row_per_lemma_language_tier
      seed_two_docs
      rebuild!

      # d1: sum in 2 passages (gold lat), et in 1, hostis in 1; d2: λογος silver grc.
      assert_equal(
        [{ lemma_folded: "et", language: "lat", tier: "gold", passage_count: 1 },
         { lemma_folded: "hostis", language: "lat", tier: "gold", passage_count: 1 },
         { lemma_folded: "sum", language: "lat", tier: "gold", passage_count: 2 },
         { lemma_folded: "λογοσ", language: "grc", tier: "silver", passage_count: 1 }],
        freq_rows
      )
    end

    def test_passage_frequency_not_token_frequency
      # "sum" appears 3 times as a TOKEN across 2 passages — the count is 2.
      d = make_document(urn: "urn:d")
      make_passage(d, urn: "urn:d:1", sequence: 0, lemmas: %w[sum sum])
      make_passage(d, urn: "urn:d:2", sequence: 1, lemmas: %w[sum])
      rebuild!

      row = freq_rows.find { |r| r[:lemma_folded] == "sum" }
      assert_equal 2, row[:passage_count]
    end

    def test_available_false_before_build_true_after
      refute Nabu::Store::LemmaFrequencies.available?(@fulltext)
      seed_two_docs
      rebuild!
      assert Nabu::Store::LemmaFrequencies.available?(@fulltext)
    end

    # -- readers -------------------------------------------------------------

    def test_gold_total_sums_only_gold_rows
      seed_two_docs
      rebuild!

      # gold passage-lemma rows: et(1) + hostis(1) + sum(2) = 4; silver excluded.
      assert_equal 4, Nabu::Store::LemmaFrequencies.gold_total(@fulltext)
    end

    # The per-tier total is the passage_lemmas row count of that tier,
    # exactly (the list census's silver-shelf cell reads it, never a count
    # over the big table).
    def test_tier_total_equals_the_tier_row_count
      make_passage(make_document(urn: "urn:g", language: "chu"),
                   urn: "urn:g:1", sequence: 0, language: "chu", lemmas: %w[bog bog]) # one folded lemma
      make_passage(make_document(urn: "urn:s", source: @silver, language: "chu"),
                   urn: "urn:s:1", sequence: 0, language: "chu", lemmas: %w[bog rab])
      rebuild!

      %w[gold silver].each do |tier|
        assert_equal @fulltext[:passage_lemmas].where(tier: tier).count,
                     Nabu::Store::LemmaFrequencies.tier_total(@fulltext, tier), tier
      end
      assert_equal 2, Nabu::Store::LemmaFrequencies.tier_total(@fulltext, "silver")
      assert_equal 0, Nabu::Store::LemmaFrequencies.tier_total(@fulltext, "equivalence")
    end

    def test_gold_frequencies_sum_across_languages
      d1 = make_document(urn: "urn:d1", language: "lat")
      make_passage(d1, urn: "urn:d1:1", sequence: 0, language: "lat", lemmas: %w[a])
      d2 = make_document(urn: "urn:d2", language: "grc")
      make_passage(d2, urn: "urn:d2:1", sequence: 0, language: "grc", lemmas: %w[a])
      rebuild!(lemma_tiers: {})

      # "a" occurs once in lat and once in grc — the vocab reader sums across
      # languages (its cross-language collapse), so corpus_freq[a] == 2.
      assert_equal({ "a" => 2 }, Nabu::Store::LemmaFrequencies.gold_frequencies(@fulltext, ["a"]))
    end

    def test_language_tier_counts_split_by_tier
      make_passage(make_document(urn: "urn:g", language: "chu"),
                   urn: "urn:g:1", sequence: 0, language: "chu", lemmas: %w[bog bog])
      make_passage(make_document(urn: "urn:s", source: @silver, language: "chu"),
                   urn: "urn:s:1", sequence: 0, language: "chu", lemmas: %w[bog])
      # "bog" appears in one gold passage and one silver passage of chu.
      rebuild!

      counts = Nabu::Store::LemmaFrequencies.language_tier_counts(@fulltext, language: "chu", folded: ["bog"])
      assert_equal({ "gold" => 1, "silver" => 1 }, counts["bog"])
    end

    # -- the sacred equivalence: incremental refresh == wholesale rebuild ----

    def test_refresh_source_leaves_freq_table_identical_to_wholesale
      seed_two_docs
      rebuild!
      wholesale = freq_rows

      # Mutate the gold source: drop "et", add "castra"; re-sync just that source
      # through the incremental index path, then compare. The passages are
      # REVISED in place, as the loader does — the catalog never hard-deletes
      # a passage, so a urn keeps its passage id (the lemma table's key).
      { "urn:d1:1" => %w[sum castra], "urn:d1:2" => %w[hostis] }.each do |urn, lemmas|
        tokens = lemmas.map { |lemma| { "lemma" => lemma, "form" => lemma } }
        Nabu::Store::Passage.first(urn: urn).update(
          text: lemmas.join(" "), text_normalized: lemmas.join(" "),
          annotations_json: JSON.generate({ "tokens" => tokens })
        )
      end
      Nabu::Store::Indexer.refresh_source!(catalog: @catalog, fulltext: @fulltext,
                                           slug: "proiel", lemma_tiers: { "auto" => "silver" })
      incremental = freq_rows

      # A fresh full rebuild of the same catalog is the reference.
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext,
                                    lemma_tiers: { "auto" => "silver" })
      reference = freq_rows

      refute_equal wholesale, reference, "the mutation must actually change the table"
      assert_equal reference, incremental, "refresh_source! must match a full rebuild exactly"
    end

    def test_refresh_source_prunes_rows_that_reach_zero
      d = make_document(urn: "urn:only")
      make_passage(d, urn: "urn:only:1", sequence: 0, lemmas: %w[unicum])
      rebuild!(lemma_tiers: {})
      assert(freq_rows.any? { |r| r[:lemma_folded] == "unicum" })

      # Withdraw the sole passage attesting "unicum"; refresh removes the row.
      Nabu::Store::Passage.where(urn: "urn:only:1").update(withdrawn: true)
      Nabu::Store::Indexer.refresh_source!(catalog: @catalog, fulltext: @fulltext,
                                           slug: "proiel", lemma_tiers: {})
      refute(freq_rows.any? { |r| r[:lemma_folded] == "unicum" }, "a zeroed row is pruned")
    end

    # -- the totals: one row per (language, tier) ------------------------------

    def totals_rows
      @fulltext[Nabu::Store::LemmaFrequencies::TOTALS_TABLE]
        .order(:language, :tier).select(:language, :tier, :passage_count).all
    end

    # The totals the readers would sum from the big table, grouped the same way.
    def summed_totals
      @fulltext[Nabu::Store::LemmaFrequencies::TABLE]
        .group(:language, :tier).order(:language, :tier)
        .select(:language, :tier, Sequel.function(:sum, :passage_count).as(:passage_count)).all
    end

    def reader_answers
      freq = Nabu::Store::LemmaFrequencies
      { gold_total: freq.gold_total(@fulltext),
        silver: freq.tier_total(@fulltext, "silver"),
        none: freq.tier_total(@fulltext, "equivalence"),
        languages: freq.gold_language_totals(@fulltext),
        lat: freq.gold_language_total(@fulltext, "lat"),
        missing: freq.gold_language_total(@fulltext, "xxx"),
        ranked: freq.gold_languages(@fulltext),
        layer: freq.language_total(@fulltext, language: "grc", tiers: %w[gold silver]) }
    end

    def seed_three_languages
      seed_two_docs
      make_passage(make_document(urn: "urn:g", language: "grc"),
                   urn: "urn:g:1", sequence: 0, language: "grc", lemmas: %w[λογος και])
    end

    def test_rebuild_derives_the_totals_per_language_and_tier
      seed_three_languages
      rebuild!

      assert_equal summed_totals, totals_rows
      assert_equal [{ language: "grc", tier: "gold", passage_count: 2 },
                    { language: "grc", tier: "silver", passage_count: 1 },
                    { language: "lat", tier: "gold", passage_count: 4 }], totals_rows
    end

    # The readers answer from the totals: a changed total is what they
    # return (proof that the big table is not summed).
    def test_readers_answer_from_the_totals
      seed_three_languages
      rebuild!
      @fulltext[Nabu::Store::LemmaFrequencies::TOTALS_TABLE].where(language: "lat").update(passage_count: 40)

      answers = reader_answers
      assert_equal 42, answers[:gold_total]
      assert_equal 40, answers[:lat]
      assert_equal [["lat", 40], ["grc", 2]], answers[:ranked]
    end

    # A fulltext without the totals (or with an empty totals table)
    # answers as before, from the sum over the big table — the same numbers.
    def test_readers_fall_back_to_the_sum_when_the_totals_are_missing_or_empty
      seed_three_languages
      rebuild!
      with_totals = reader_answers
      assert_equal({ gold_total: 6, silver: 1, none: 0, languages: { "grc" => 2, "lat" => 4 }, lat: 4,
                     missing: 0, ranked: [["lat", 4], ["grc", 2]], layer: 3 }, with_totals)

      @fulltext[Nabu::Store::LemmaFrequencies::TOTALS_TABLE].delete
      assert_equal with_totals, reader_answers, "an empty totals table falls back to the sum"
      @fulltext.drop_table(Nabu::Store::LemmaFrequencies::TOTALS_TABLE)
      assert_equal with_totals, reader_answers, "a missing totals table falls back to the sum"
    end

    # The indexer keeps the totals: a source re-indexed through the
    # incremental path leaves them equal to a wholesale derivation.
    def test_refresh_source_keeps_the_totals_equal_to_wholesale
      seed_three_languages
      rebuild!
      before = totals_rows
      Nabu::Store::Passage.first(urn: "urn:d1:2").update(withdrawn: true)
      make_passage(Nabu::Store::Document.first(urn: "urn:d1"), urn: "urn:d1:3", sequence: 2, lemmas: %w[castra])
      Nabu::Store::Indexer.refresh_source!(catalog: @catalog, fulltext: @fulltext,
                                           slug: "proiel", lemma_tiers: { "auto" => "silver" })

      refute_equal before, totals_rows, "the change must move a total"
      assert_equal summed_totals, totals_rows
      incremental = totals_rows
      rebuild!
      assert_equal totals_rows, incremental
    end

    # The silver layer's own frequency upserts move the totals too.
    def test_added_counts_move_the_totals
      seed_three_languages
      rebuild!
      Nabu::Store::LemmaFrequencies.add_counts!(@fulltext, { %w[frons lat silver] => 2, %w[sum lat gold] => 1 })

      assert_equal summed_totals, totals_rows
      assert_equal({ language: "lat", tier: "silver", passage_count: 2 },
                   totals_rows.find { |row| row[:language] == "lat" && row[:tier] == "silver" })
    end

    # The builder alone (rake builders:lemma_totals): fills a fulltext
    # whose frequency table predates the totals.
    def test_rebuild_totals_fills_a_fulltext_that_lacks_them
      seed_three_languages
      rebuild!
      @fulltext.drop_table(Nabu::Store::LemmaFrequencies::TOTALS_TABLE)

      assert_equal 3, Nabu::Store::LemmaFrequencies.rebuild_totals!(@fulltext)
      assert_equal summed_totals, totals_rows
    end

    def test_rebuild_totals_without_a_frequency_table_returns_nil
      assert_nil Nabu::Store::LemmaFrequencies.rebuild_totals!(@fulltext)
      refute @fulltext.table_exists?(Nabu::Store::LemmaFrequencies::TOTALS_TABLE)
    end

    def builder_law_catalog
      seed_two_docs
      rebuild!
      @fulltext
    end

    def builder_law_build!(db) = Nabu::Store::LemmaFrequencies.rebuild!(db)

    def builder_law_starve!(db) = db.drop_table(Nabu::Store::Indexer::LEMMA_TABLE)

    def builder_law_rows(db) = db[Nabu::Store::LemmaFrequencies::TABLE]
  end

  # The totals builder on its own (rake builders:lemma_totals) obeys the
  # builder law: starved of its frequency rows, it keeps the old totals.
  class LemmaFrequencyTotalsBuilderTest < Minitest::Test
    include StoreTestDB
    include BuilderWriteLaw

    def builder_law_catalog
      store_test_db
      fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      source = Nabu::Store::Source.create(slug: "proiel", name: "PROIEL", adapter_class: "TestAdapter",
                                          license_class: "open")
      document = Nabu::Store::Document.create(source_id: source.id, urn: "urn:d", title: "T", language: "lat",
                                              content_sha256: "x", revision: 1)
      Nabu::Store::Passage.create(
        document_id: document.id, urn: "urn:d:1", sequence: 0, language: "lat", text: "sum", text_normalized: "sum",
        annotations_json: JSON.generate({ "tokens" => [{ "lemma" => "sum", "form" => "sum" }] }),
        content_sha_raw: "x", revision: 1
      )
      Nabu::Store::Indexer.rebuild!(catalog: Nabu::Store::Source.db, fulltext: fulltext, lemma_tiers: {})
      fulltext
    end

    def builder_law_build!(db) = Nabu::Store::LemmaFrequencies.rebuild_totals!(db)

    def builder_law_starve!(db) = db[Nabu::Store::LemmaFrequencies::TABLE].delete

    def builder_law_rows(db) = db[Nabu::Store::LemmaFrequencies::TOTALS_TABLE]
  end
end
