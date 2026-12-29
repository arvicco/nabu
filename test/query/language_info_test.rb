# frozen_string_literal: true

require "test_helper"
require "json"

module Query
  # Nabu::Query::LanguageInfo (P18-4): the live relevance behind
  # `nabu language` — corpus documents/passages, gold-lemma rows, dictionary
  # shelves, and reconstruction-crosswalk edges, computed at query time from
  # the handles. The reflex side loads from the real wiktionary-recon
  # fixtures; the corpus side is store-level rows with gold annotations
  # through the real Indexer (the etym-test rig).
  class LanguageInfoTest < Minitest::Test
    include StoreTestDB

    # The shelf load is identical for every test: replayed once per class
    # into a template, each test gets its own fresh copy (StoreTestDB).
    def setup
      @catalog = class_template_db do |db|
        recon = Nabu::Store::Source.create(
          slug: "wiktionary-recon", name: "Wiktionary reconstructions",
          adapter_class: "Nabu::Adapters::WiktionaryRecon", license_class: "attribution"
        )
        Nabu::Store::DictionaryLoader.new(db: db, source: recon)
                                     .load_from(Nabu::Adapters::WiktionaryRecon.new,
                                                workdir: Nabu::TestSupport.fixtures("wiktionary-recon"))
        Nabu::Store::Source.create(
          slug: "texts", name: "Texts", adapter_class: "TestAdapter", license_class: "open"
        )
        Nabu::Store::Source.create(
          slug: "more-texts", name: "More", adapter_class: "TestAdapter", license_class: "open"
        )
      end
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      @texts = Nabu::Store::Source.first!(slug: "texts")
      @more = Nabu::Store::Source.first!(slug: "more-texts")
    end

    def teardown
      @fulltext.disconnect
    end

    def make_document(source:, language:, urn:, passages: 1, withdrawn: false, lemma: nil)
      document = Nabu::Store::Document.create(
        source_id: source.id, urn: urn, title: "T", language: language,
        content_sha256: "x", revision: 1, withdrawn: withdrawn
      )
      passages.times do |i|
        annotations = lemma ? JSON.generate({ "tokens" => [{ "lemma" => lemma, "form" => lemma }] }) : "{}"
        Nabu::Store::Passage.create(
          document_id: document.id, urn: "#{urn}:#{i + 1}", sequence: i,
          language: language, text: "t", text_normalized: "t",
          annotations_json: annotations, content_sha_raw: "x", revision: 1
        )
      end
    end

    # Rows here are seeded DIRECTLY (bypassing the loader), so the write-time
    # census must be re-derived before reading (P42-0: the corpus grain reads
    # source_stats when the table exists).
    def info
      Nabu::Store::SourceStats.derive!(@catalog, note: "test seed")
      Nabu::Query::LanguageInfo.new(catalog: @catalog, fulltext: @fulltext)
    end

    def test_relevance_counts_docs_passages_lemmas_shelves_and_edges
      make_document(source: @texts, language: "chu", urn: "urn:nabu:test:chu:1", passages: 2, lemma: "богъ")
      make_document(source: @more, language: "chu", urn: "urn:nabu:test:chu:2")
      make_document(source: @texts, language: "chu", urn: "urn:nabu:test:chu:w", withdrawn: true)
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)

      rel = info.relevance("chu")
      assert_equal 2, rel.documents, "withdrawn documents never count"
      assert_equal 3, rel.passages
      assert_equal 2, rel.lemma_rows
      assert_empty rel.shelves, "no chu dictionary on this fixture shelf"
      assert_operator rel.reflex_edges, :>, 0, "the cu-coded edges join through language=chu"
      assert_equal ["cu"], rel.edge_codes.keys, "chu's edges arrive as Wiktionary's cu"
      assert_equal({ "texts" => 1, "more-texts" => 1 }, rel.sources,
                   "per-source counts skip the withdrawn document too")
      refute rel.empty?
    end

    # P26-0: the language card's lemma_rows line SAYS gold — silver
    # (automatic) rows must not inflate it, in relevance or in --list.
    def test_lemma_rows_count_gold_tier_only
      make_document(source: @texts, language: "chu", urn: "urn:nabu:test:chu:1",
                    passages: 2, lemma: "богъ")
      make_document(source: @more, language: "chu", urn: "urn:nabu:test:chu:2",
                    passages: 3, lemma: "богъ")
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext,
                                    lemma_tiers: { "more-texts" => "silver" })

      assert_equal 2, info.relevance("chu").lemma_rows,
                   "the card's gold label stays honest — silver rows excluded"
      held = info.held.find { |h| h.code == "chu" }
      assert_equal 2, held.lemma_rows
    end

    # The automatic rows are counted BESIDE the gold ones, never into them:
    # a language whose only lemma layer is automatic (Classical Syriac's
    # tagged corpus) must not read as having none.
    def test_silver_lemma_rows_are_counted_beside_gold
      make_document(source: @texts, language: "chu", urn: "urn:nabu:test:chu:1",
                    passages: 2, lemma: "богъ")
      make_document(source: @more, language: "syc", urn: "urn:nabu:test:syc:1",
                    passages: 3, lemma: "ܐܠܗܐ")
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext,
                                    lemma_tiers: { "more-texts" => "silver" })

      syc = info.held.find { |h| h.code == "syc" }
      assert_equal 0, syc.lemma_rows, "no gold rows for the silver-only language"
      assert_equal 3, syc.silver_lemma_rows, "the automatic rows are shown beside"
      assert_equal 0, info.held.find { |h| h.code == "chu" }.silver_lemma_rows
      assert_equal 3, info.relevance("syc").silver_lemma_rows
      assert_equal 0, info.relevance("syc").lemma_rows
      refute info.relevance("syc").empty?
    end

    # P45-r3 (owner report: `axis romance` took ~30 s): per-language gold
    # lemma counts are a read-time PROBE against the write-time
    # lemma_frequencies shelf (P42-1) — never a live COUNT over the
    # 16M-row passage_lemmas index (the P42 doctrine: corpus-cost work at
    # write time, probes at read time). Proof of path: with the freq shelf
    # built, the live rows can vanish and the counts still serve.
    def test_lemma_counts_read_the_write_time_freq_shelf_not_the_live_index
      make_document(source: @texts, language: "chu", urn: "urn:nabu:test:chu:1",
                    passages: 2, lemma: "богъ")
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
      @fulltext[Nabu::Store::Indexer::LEMMA_TABLE].delete

      assert_equal 2, info.relevance("chu").lemma_rows,
                   "relevance must read lemma_frequencies, not count passage_lemmas live"
      held = info.held.find { |h| h.code == "chu" }
      refute_nil held, "held must still list the language off the freq shelf"
      assert_equal 2, held.lemma_rows
      assert_equal 2, info.gold_rows_for(%w[chu qqq]),
                   "the axis card's one-query set probe reads the shelf too"
    end

    def test_relevance_for_a_shelf_language_counts_entries
      rel = info.relevance("sla-pro")
      shelf = rel.shelves.find { |s| s.slug == "wiktionary-sla-pro" } || flunk("sla-pro shelf missing")
      assert_operator shelf.entries, :>, 0
      assert_operator rel.reflex_edges, :>, 0, "PIE/PBS descendants name Proto-Slavic forms"
      assert_equal 0, rel.documents
    end

    # A shelf's entries are read off the dictionary census (the card law:
    # cards touch only precompiled data), not counted live; a shelf the
    # census does not carry yet is counted live.
    def test_shelf_entries_come_from_the_dictionary_census
      live = info.relevance("sla-pro").shelves.find { |s| s.slug == "wiktionary-sla-pro" }.entries
      Nabu::Store::DictionaryStats.rebuild!(catalog: @catalog, lects: nil)
      dictionary = @catalog[:dictionaries].where(slug: "wiktionary-sla-pro").get(:id)
      @catalog[:dictionary_stats].where(dictionary_id: dictionary).update(entries: live + 7)
      assert_equal live + 7, info.relevance("sla-pro").shelves.find { |s| s.slug == "wiktionary-sla-pro" }.entries,
                   "the census answers"
      @catalog[:dictionary_stats].where(dictionary_id: dictionary).delete
      assert_equal live, info.relevance("sla-pro").shelves.find { |s| s.slug == "wiktionary-sla-pro" }.entries,
                   "a shelf the census lacks is counted live"
    end

    def test_relevance_for_a_tail_code_counts_verbatim_edges_only
      rel = info.relevance("zle-ort")
      assert_operator rel.reflex_edges, :>, 0
      assert_equal ["zle-ort"], rel.edge_codes.keys
      assert_equal 0, rel.documents
      assert_equal 0, rel.lemma_rows
    end

    def test_unknown_code_relevance_is_empty
      assert info.relevance("qqq").empty?
    end

    def test_held_lists_corpus_lemma_and_shelf_languages_only
      make_document(source: @texts, language: "chu", urn: "urn:nabu:test:chu:1", lemma: "богъ")
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)

      held = info.held
      codes = held.map(&:code)
      assert_includes codes, "chu"
      assert_includes codes, "sla-pro", "shelf languages are held"
      refute_includes codes, "zle-ort", "the etymology tail is NOT the held list"
      chu = held.find { |h| h.code == "chu" }
      assert_equal 1, chu.documents
      assert_equal 1, chu.lemma_rows
    end

    # One language, one code: --list folds the stored spellings of one
    # language under the registry's code (Query::LanguageAliases#canonical
    # — the fold the search filter expands through), summing them and
    # naming the codes it summed. Real stored pairs: en/eng, fr/fra.
    def test_held_folds_the_stored_codes_of_one_language
      make_document(source: @texts, language: "en", urn: "urn:nabu:test:en:1", passages: 2)
      make_document(source: @more, language: "eng", urn: "urn:nabu:test:eng:1")
      make_document(source: @more, language: "eng", urn: "urn:nabu:test:eng:2")
      make_document(source: @texts, language: "fra", urn: "urn:nabu:test:fra:1")

      held = info.held
      codes = held.map(&:code)
      refute_includes codes, "eng", "eng folds under the registry's en"
      refute_includes codes, "fra", "fra folds under fr"
      en = held.find { |h| h.code == "en" } || flunk("en missing")
      assert_equal 3, en.documents
      assert_equal %w[eng en], en.stored, "the stored codes summed, largest first"
      fr = held.find { |h| h.code == "fr" } || flunk("fr missing")
      assert_equal %w[fra], fr.stored
    end

    def test_degrades_without_a_fulltext_handle
      rel = Nabu::Query::LanguageInfo.new(catalog: @catalog).relevance("chu")
      assert_equal 0, rel.lemma_rows
    end

    # P48-r3: the axis card's languages line — one merged doc-or-entry
    # count per code over a member slug set, holdings descending (ties by
    # code). The counts are the honesty mechanism: a code a member barely
    # touches reads as its real small number beside the big holdings.
    def test_language_holdings_for_merges_doc_and_entry_counts_descending
      make_document(source: @texts, language: "chu", urn: "urn:nabu:test:chu:1", passages: 2)
      make_document(source: @texts, language: "chu", urn: "urn:nabu:test:chu:2")
      make_document(source: @texts, language: "lat", urn: "urn:nabu:test:lat:1")
      make_document(source: @more, language: "chu", urn: "urn:nabu:test:chu:3")
      make_document(source: @texts, language: "got", urn: "urn:nabu:test:got:w", withdrawn: true)

      holdings = info.language_holdings_for(%w[texts wiktionary-recon])
      counts = holdings.to_h
      assert_equal 2, counts["chu"], "documents count, not passages — and only the named slugs"
      assert_equal 1, counts["lat"]
      refute_includes counts.keys, "got", "withdrawn documents never count"
      sla = counts.fetch("sla-pro") { flunk "shelf languages must ride entry counts" }
      assert_operator sla, :>, 0
      assert_equal holdings.sort_by { |code, count| [-count, code] }, holdings,
                   "holdings descending, ties by code"
      assert_empty info.language_holdings_for(%w[nope]), "an unknown slug set holds nothing"
    end

    # P48-r3 + P42 doctrine: the doc counts behind the languages line are a
    # read-time probe of the write-time source_stats_languages shelf — never
    # a live documents scan at card time. Proof of path: with stats derived,
    # the live rows can vanish and the counts still serve.
    def test_language_holdings_read_the_write_time_stats_not_live_documents
      make_document(source: @texts, language: "chu", urn: "urn:nabu:test:chu:1", passages: 2)
      make_document(source: @texts, language: "chu", urn: "urn:nabu:test:chu:2")
      probe = info
      @catalog[:passages].delete
      @catalog[:documents].delete

      assert_equal [["chu", 2]], probe.language_holdings_for(%w[texts]),
                   "doc counts must read source_stats_languages, not scan documents live"
    end

    # The pre-019 catalog contract: without the stats tables the live
    # fallback produces the identical holdings list.
    def test_language_holdings_fallback_without_stats_is_identical
      make_document(source: @texts, language: "chu", urn: "urn:nabu:test:chu:1", passages: 2)
      make_document(source: @texts, language: "lat", urn: "urn:nabu:test:lat:1")

      with_stats = info.language_holdings_for(%w[texts wiktionary-recon])
      @catalog.drop_table(:source_stats_languages)
      @catalog.drop_table(:source_stats)
      fallback = Nabu::Query::LanguageInfo.new(catalog: @catalog)
      assert_equal with_stats, fallback.language_holdings_for(%w[texts wiktionary-recon]),
                   "the pre-019 fallback must produce the identical holdings list"
    end

    # P48-r3: the language card's axes seam — every source slug holding a
    # code, by live document (stats-backed) or dictionary shelf.
    def test_holding_slugs_names_doc_and_shelf_sources
      make_document(source: @texts, language: "chu", urn: "urn:nabu:test:chu:1")
      make_document(source: @more, language: "got", urn: "urn:nabu:test:got:w", withdrawn: true)

      probe = info
      assert_equal %w[texts], probe.holding_slugs("chu")
      assert_equal %w[wiktionary-recon], probe.holding_slugs("sla-pro"),
                   "a shelf language names its dictionary's source"
      assert_empty probe.holding_slugs("got"), "a withdrawn-only code has no holder"
      assert_empty probe.holding_slugs("qqq")
    end

    # P42-0: the corpus grain reads source_stats when present, live
    # aggregates when not — same Relevance/Held either way (pre-019 catalog
    # contract).
    def test_relevance_and_held_are_identical_with_and_without_source_stats
      make_document(source: @texts, language: "chu", urn: "urn:nabu:test:chu:1", passages: 2)
      make_document(source: @more, language: "chu", urn: "urn:nabu:test:chu:2")
      make_document(source: @texts, language: "chu", urn: "urn:nabu:test:chu:w", withdrawn: true)

      with_stats = info
      results = [with_stats.relevance("chu"), with_stats.held]
      @catalog.drop_table(:source_stats_languages)
      @catalog.drop_table(:source_stats)
      fallback = Nabu::Query::LanguageInfo.new(catalog: @catalog, fulltext: @fulltext)
      assert_equal results, [fallback.relevance("chu"), fallback.held],
                   "the pre-019 fallback must produce identical relevance and held lists"
    end

    # -- P57-4: language_source_pairs, the stage-ladder read -----------------------

    def test_language_source_pairs_groups_by_language_and_source_slug
      make_document(source: @texts, language: "lat", urn: "urn:nabu:test:lat:1")
      make_document(source: @texts, language: "lat", urn: "urn:nabu:test:lat:2")
      make_document(source: @more, language: "lat", urn: "urn:nabu:test:lat:3")
      make_document(source: @texts, language: "chu", urn: "urn:nabu:test:chu:1")
      make_document(source: @texts, language: "lat", urn: "urn:nabu:test:lat:w", withdrawn: true)

      pairs = info.language_source_pairs
      assert_equal 2, pairs.fetch(%w[lat texts]), "two live lat/texts documents"
      assert_equal 1, pairs.fetch(%w[lat more-texts])
      assert_equal 1, pairs.fetch(%w[chu texts])
    end

    def test_language_source_pairs_fallback_without_stats_is_identical
      make_document(source: @texts, language: "lat", urn: "urn:nabu:test:lat:1", passages: 2)
      make_document(source: @more, language: "lat", urn: "urn:nabu:test:lat:2")

      with_stats = info.language_source_pairs
      @catalog.drop_table(:source_stats_languages)
      @catalog.drop_table(:source_stats)
      fallback = Nabu::Query::LanguageInfo.new(catalog: @catalog)
      assert_equal with_stats, fallback.language_source_pairs,
                   "the pre-019 fallback must produce the identical (language, source) pair counts"
    end

    # -- P106-3 (generalization 2): the dictionary GROUP — answers from dictionary_stats --

    LECTS_FIXTURES = Nabu::TestSupport.fixtures("nabu-lects")
    LECT_OVERRIDES_PATH = File.join(Nabu::Config::PROJECT_ROOT, "config", "lect_overrides.yml")

    def lects_registry
      Nabu::Lects.load(LECTS_FIXTURES, overrides_path: LECT_OVERRIDES_PATH)
    end

    def seed_dictionary_stats
      # Rows as Store::DictionaryStats would derive them: la-med resolves
      # under lat (lat:med), lat is the anchor itself, akk-x-unruled is a
      # censused-unresolved code (NULL lect; akk-x-mbperi, the old example,
      # resolves since the Oracc dialect-code codemap wave).
      lexica = @texts.id
      [{ slug: "ls", language: "la-med", lect: "lat:med", entries: 30 },
       { slug: "lewis", language: "lat", lect: "lat", entries: 20 },
       { slug: "oracc-mb", language: "akk-x-unruled", lect: nil, entries: 5 }].each do |row|
        dict_id = @catalog[:dictionaries].insert(source_id: lexica, slug: row[:slug],
                                                 title: row[:slug].upcase, language: row[:language])
        @catalog[:dictionary_stats].insert(dictionary_id: dict_id, slug: row[:slug],
                                           source_id: lexica, language: row[:language],
                                           lect: row[:lect], entries: row[:entries])
      end
    end

    def test_dictionary_group_collects_every_shelf_under_the_resolved_node
      seed_dictionary_stats
      group = info.dictionary_group("lat", lects: lects_registry)
      assert_equal "lat", group.node
      assert_equal %w[ls lewis], group.rows.map { |row| row[:slug] },
                   "lat:med scopes UNDER lat (prefix semantics), entries descending"
      assert_equal 50, group.total
    end

    def test_dictionary_group_for_an_unresolved_code_groups_by_the_code_itself
      seed_dictionary_stats
      group = info.dictionary_group("akk-x-unruled", lects: lects_registry)
      assert_nil group.node
      assert_equal(%w[oracc-mb], group.rows.map { |row| row[:slug] })
      assert_equal 5, group.total
    end

    def test_dictionary_group_without_the_stats_table_is_nil
      @catalog.drop_table(:dictionary_stats)
      assert_nil info.dictionary_group("lat", lects: lects_registry)
    end

    def test_dictionary_group_on_an_underived_catalog_is_nil
      # Table present (migration ran) but never derived: feature-off, the
      # card keeps its live shelves block — never a false empty group.
      assert_nil info.dictionary_group("lat", lects: lects_registry)
    end

    def test_dictionary_group_without_a_registry_groups_by_code
      seed_dictionary_stats
      group = info.dictionary_group("la-med", lects: nil)
      assert_nil group.node
      assert_equal(%w[ls], group.rows.map { |row| row[:slug] })
    end
  end
end
