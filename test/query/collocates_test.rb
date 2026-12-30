# frozen_string_literal: true

require "test_helper"

module Query
  # Nabu::Query::Collocates: a node lemma's company, ranked by logDice over
  # passage co-occurrence. A fresh catalog, a separate fulltext and the real
  # Indexer, so passage_lemmas and lemma_frequencies are what a rebuild
  # writes.
  class CollocatesTest < Minitest::Test
    include StoreTestDB

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      @source = Nabu::Store::Source.create(slug: "proiel", name: "PROIEL", adapter_class: "TestAdapter",
                                           license_class: "nc")
      @document = Nabu::Store::Document.create(source_id: @source.id, urn: "urn:d:grc", title: "Doc",
                                               language: "grc", content_sha256: "x", revision: 1)
      @sequence = 0
    end

    def teardown
      @fulltext.disconnect
    end

    def passage(*lemmas, language: "grc", withdrawn: false)
      @sequence += 1
      tokens = lemmas.map { |lemma| { "lemma" => lemma, "form" => lemma } }
      Nabu::Store::Passage.create(
        document_id: @document.id, urn: "urn:d:grc:#{@sequence}", sequence: @sequence, language: language,
        text: lemmas.join(" "), text_normalized: Nabu::Normalize.search_form(lemmas.join(" "), language: language),
        annotations_json: JSON.generate({ "tokens" => tokens }), content_sha_raw: "x", revision: 1,
        withdrawn: withdrawn
      )
    end

    # λόγος in ten passages: θεός beside it in six (and in no other
    # passage), καί in eight of them but in thirty passages without it,
    # ἄρτος beside it once.
    def seed
      6.times { passage("λόγος", "θεός", "καί", ",") }
      2.times { passage("λόγος", "καί") }
      passage("λόγος", "ἄρτος")
      passage("λόγος")
      30.times { passage("καί", "ἄρτος") }
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
    end

    def run_query(lemma = "λόγος", **)
      Nabu::Query::Collocates.new(catalog: @catalog, fulltext: @fulltext).run(lemma, language: "grc", **)
    end

    def log_dice(together, node, frequency) = 14 + Math.log2(2.0 * together / (node + frequency))

    def test_ranks_by_log_dice_with_counts
      seed
      result = run_query(min: 1)
      assert_equal :ok, result.status
      assert_equal 10, result.node_passages
      refute result.sampled?
      theos, kai, artos = result.rows
      assert_equal ["θεός", 6, 6], [theos.lemma, theos.together, theos.frequency]
      assert_in_delta log_dice(6, 10, 6), theos.log_dice, 1e-9
      assert_equal ["καί", 8, 38], [kai.lemma, kai.together, kai.frequency]
      assert_in_delta log_dice(8, 10, 38), kai.log_dice, 1e-9
      assert_equal ["ἄρτος", 1, 31], [artos.lemma, artos.together, artos.frequency]
      assert_equal 3, result.rows.size, "the node is never its own collocate, punctuation never one"
    end

    def test_min_drops_rare_company_and_limit_caps
      seed
      assert_equal %w[θεός καί], run_query(min: 5).rows.map(&:lemma)
      assert_equal %w[θεός], run_query(min: 1, limit: 1).rows.map(&:lemma)
    end

    # Past the ceiling an evenly spread sample is read, and f_xy scales by
    # the share read; the result names both numbers.
    def test_a_common_node_is_sampled_and_scaled
      seed
      result = Nabu::Query::Collocates.new(catalog: @catalog, fulltext: @fulltext, read_ceiling: 5)
                                      .run("λόγος", language: "grc", min: 1)
      assert_equal [10, 5], [result.node_passages, result.read_passages]
      assert result.sampled?
      theos = result.rows.find { |row| row.lemma == "θεός" }
      assert_in_delta log_dice(theos.together * 2.0, 10, 6), theos.log_dice, 1e-9
    end

    # A passage the length of a chapter holds every frequent word, so
    # beside a common node the function words outrank its true company
    # (res in Latin, once the machine lemmas of whole chapters were in:
    # quod, ipse, sed above publicus). A passage carrying more lemmas than
    # the cap is left out of "together" and of the node's own count, and
    # the answer says how many of those read it left out.
    def test_a_chapter_sized_passage_is_left_out_of_the_count
      4.times { passage("λόγος", "θεός") }
      6.times { passage("λόγος", "καί", "δέ", "ὁ", "εἰμί") }
      10.times { passage("καί", "δέ", "ὁ", "εἰμί") }
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
      result = Nabu::Query::Collocates.new(catalog: @catalog, fulltext: @fulltext, long_passage: 4)
                                      .run("λόγος", language: "grc", min: 1)
      assert_equal [10, 10, 6], [result.node_passages, result.read_passages, result.left_out]
      assert_equal %w[θεός], result.rows.map(&:lemma), "the long passages' company is not counted"
      assert_in_delta log_dice(4, 4, 4), result.rows.first.log_dice, 1e-9, "f_x counts the short passages"
      at_cap = Nabu::Query::Collocates.new(catalog: @catalog, fulltext: @fulltext, long_passage: 5)
                                      .run("λόγος", language: "grc", min: 1)
      assert_equal %w[δέ εἰμί θεός καί ὁ], at_cap.rows.map(&:lemma).sort, "a passage at the cap is kept"
    end

    def test_states_without_an_index_or_an_attestation
      assert_equal :no_index,
                   Nabu::Query::Collocates.new(catalog: @catalog, fulltext: nil).run("λόγος", language: "grc").status
      seed
      assert_equal :unattested, run_query("ἀρετή").status
    end

    def test_a_frequency_table_missing_is_a_state_never_a_scan
      seed
      @fulltext.drop_table(Nabu::Store::LemmaFrequencies::TABLE)
      assert_equal :no_frequencies, run_query.status
    end

    def test_lines_open_the_passages_holding_both
      seed
      lines = Nabu::Query::Collocates.new(catalog: @catalog, fulltext: @fulltext)
                                     .lines("λόγος", with: "θεός", language: "grc", limit: 4)
      assert_equal 6, lines.total
      assert_equal 4, lines.lines.size
      assert_equal "urn:d:grc:1", lines.lines.first.urn
      assert_equal "proiel", lines.lines.first.source
      excluded = Nabu::Query::Collocates.new(catalog: @catalog, fulltext: @fulltext)
                                        .lines("λόγος", with: "θεός", language: "grc", exclude_licenses: %w[nc])
      assert_equal [6, []], [excluded.total, excluded.lines]
    end
  end
end
