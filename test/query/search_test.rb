# frozen_string_literal: true

require "test_helper"

module Query
  # Nabu::Query::Search (P4-2). Catalog is a fresh in-memory SQLite (the house
  # store-test pattern); the fulltext index is a SEPARATE in-memory connection
  # held open for the whole test and rebuilt from the seeded catalog with the
  # real Indexer — so the fold-both-sides contract is exercised end to end.
  class SearchTest < Minitest::Test
    include StoreTestDB

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      @open = Nabu::Store::Source.create(
        slug: "open", name: "Open", adapter_class: "TestAdapter", license_class: "open"
      )
      @nc = Nabu::Store::Source.create(
        slug: "nc", name: "NC", adapter_class: "TestAdapter", license_class: "nc"
      )
    end

    def teardown
      @fulltext.disconnect
    end

    # -- helpers -------------------------------------------------------------

    def make_document(source:, urn:, title: "Iliad", language: "grc",
                      license_override: nil, withdrawn: false)
      Nabu::Store::Document.create(
        source_id: source.id, urn: urn, title: title, language: language,
        license_override: license_override, content_sha256: "x",
        revision: 1, withdrawn: withdrawn
      )
    end

    # text_normalized is minted the way the adapter boundary mints it
    # (Passage.new → Normalize.search_form), so every search test exercises
    # the real per-language document form (P6-4).
    def make_passage(document, urn:, text:, sequence:, language: "grc", withdrawn: false)
      Nabu::Store::Passage.create(
        document_id: document.id, urn: urn, sequence: sequence, language: language,
        text: text, text_normalized: Nabu::Normalize.search_form(text, language: language),
        content_sha_raw: "x", revision: 1, withdrawn: withdrawn
      )
    end

    def rebuild!
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
    end

    def search(query, **)
      Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext).run(query, **)
    end

    # -- tests ---------------------------------------------------------------

    # P43-2: a hit from a credited source carries the credit line (the CLI
    # search footer and the MCP match payload render from it); an ordinary hit
    # carries nil.
    def test_search_hit_carries_the_source_credit_when_present
      credit = "TITUS (J. Gippert, Frankfurt) — Avesta ed. Geldner/Westergaard"
      titus = Nabu::Store::Source.create(
        slug: "titus", name: "TITUS", adapter_class: "TestAdapter",
        license_class: "nc", credit: credit
      )
      doc = make_document(source: titus, urn: "urn:t:1", language: "ave")
      make_passage(doc, urn: "urn:t:1:a", text: "frauuarāne mazdaiiasnō", sequence: 0, language: "ave")
      plain = make_document(source: @open, urn: "urn:d:1", language: "eng")
      make_passage(plain, urn: "urn:d:1:1", text: "frauuarāne the plain one", sequence: 0, language: "eng")
      rebuild!

      credited = search("frauuarāne").find { |r| r.urn == "urn:t:1:a" }
      assert_equal credit, credited.credit
      uncredited = search("frauuarāne").find { |r| r.urn == "urn:d:1:1" }
      assert_nil uncredited.credit
    end

    def test_lang_filter_accepts_the_equivalent_iso_code_spelling
      # ger/deu are one language in two legit ISO 639-2 spellings (aes vs
      # tla-hf); the filter expands the equivalence set, fold-both-sides.
      doc = make_document(source: @open, urn: "urn:d:1", language: "deu")
      make_passage(doc, urn: "urn:d:1:1", text: "kein Mann und keine Frau", sequence: 0, language: "deu")
      rebuild!

      assert_equal 1, search("mann", lang: "ger").size, "ger must match deu passages"
      assert_equal 1, search("mann", lang: "de").size, "two-letter de too"
      assert_equal 1, search("mann", lang: "deu").size
    end

    # The registry's code map folds dan onto the da anchor: a Danish text
    # stored under either code answers --lang in either spelling, and one
    # stored under each answers both.
    def test_lang_filter_reaches_every_stored_code_of_the_registry_language
      two = make_document(source: @open, urn: "urn:d:da", language: "da")
      make_passage(two, urn: "urn:d:da:1", text: "kongen red ud", sequence: 0, language: "da")
      three = make_document(source: @open, urn: "urn:d:dan", language: "dan")
      make_passage(three, urn: "urn:d:dan:1", text: "kongen sov", sequence: 0, language: "dan")
      rebuild!

      both = %w[urn:d:da:1 urn:d:dan:1]
      assert_equal both, search("kongen", lang: "dan").map(&:urn).sort
      assert_equal both, search("kongen", lang: "da").map(&:urn).sort
    end

    # -- query-side neutralization scoping (P81-2) ---------------------

    # OWNER REPRO (2026-08-20): `search houlá` (bdcamoes, Portuguese) served
    # Romanian "hulă" passages — the Slavonic neutralizer's Latin ou→u arm
    # fired on a Latin query. The arm is now scoped to Cyrillic queries;
    # --lang asserts a language and restores its full pipeline, so the
    # damaskini diplomatic surface stays reachable on request.
    def test_latin_query_no_longer_collapses_ou_into_foreign_language_hits
      ron = make_document(source: @open, urn: "urn:d:ron", language: "ron")
      make_passage(ron, urn: "urn:d:ron:1", text: "hulă grea", sequence: 0, language: "ron")
      dam = make_document(source: @open, urn: "urn:d:chu", language: "chu")
      make_passage(dam, urn: "urn:d:chu:1", text: "kako oubi siona", sequence: 0, language: "chu")
      rebuild!

      assert_empty search("houlá"), "a Portuguese hail must not reach Romanian hulă via ou→u"
      assert_empty search("oubi"), "the bare diplomatic spelling no longer infers the Slavonic collapse"
      assert_equal ["urn:d:chu:1"], search("oubi", lang: "chu").map(&:urn),
                   "--lang chu asserts the language: its neutralizer rejoins the union"
      assert_equal ["urn:d:chu:1"], searcher.run_scan("oubi", lang: "chu").map(&:urn),
                   "the scan mode rides the same asserted-language union"
      assert_equal ["urn:d:chu:1"], search("оуби").map(&:urn),
                   "a Cyrillic-script query still folds through its own neutralizer unasked"
    end

    # -- FTS5 syntax hardening (owner report 2026-07-18: `search --help`
    # crashed with a raw fts5 backtrace; any hyphen-leading token does) ----

    def test_query_with_leading_hyphen_falls_back_to_literal_matching
      doc = make_document(source: @open, urn: "urn:d:1")
      make_passage(doc, urn: "urn:d:1:1", text: "the --help flag itself", sequence: 0, language: "eng")
      rebuild!

      results = search("--help")
      assert_equal 1, results.size, "fts5-invalid syntax must retry literally, not crash"
      assert_equal "urn:d:1:1", results.first.urn
    end

    def test_hyphenated_query_finds_the_hyphenated_text_literally
      doc = make_document(source: @open, urn: "urn:d:1")
      make_passage(doc, urn: "urn:d:1:1", text: "a beer-jug of Praeneste", sequence: 0, language: "eng")
      rebuild!

      results = search("beer-jug")
      assert_equal 1, results.size, "hyphen is an fts5 operator — the literal retry must land"
    end

    def test_unbalanced_quote_query_never_raises_a_raw_database_error
      doc = make_document(source: @open, urn: "urn:d:1")
      make_passage(doc, urn: "urn:d:1:1", text: "an unclosed thought", sequence: 0, language: "eng")
      rebuild!

      results = search('"unclosed')
      assert_equal 1, results.size, "the doubled-quote literal retry must survive an unbalanced quote"
    end

    def test_deliberate_fts_syntax_still_works_untouched
      # The REAL power syntax the fold preserves: quoted phrases and prefix
      # stars. (Uppercase AND/OR/NOT never survived the fold — it lowercases
      # them into plain terms — so they are not protected behavior.)
      doc = make_document(source: @open, urn: "urn:d:1")
      make_passage(doc, urn: "urn:d:1:1", text: "μῆνιν ἄειδε θεά", sequence: 0)
      make_passage(doc, urn: "urn:d:1:2", text: "ἄειδε μῆνιν πάλιν", sequence: 1)
      rebuild!

      phrase = search('"μηνιν αειδε"')
      assert_equal ["urn:d:1:1"], phrase.map(&:urn), "the quoted phrase must stay a phrase"
      prefix = search("μην*")
      assert_equal 2, prefix.size, "the prefix star must stay a prefix query"
    end

    # A quoted phrase is bracketed whole in the snippet. Split into its words,
    # the earliest of them won — and a one-letter word ("a") was found inside
    # another word first ("T[a]thāgata", the reader's report on 84000's Lotus
    # Sūtra).
    def test_a_quoted_phrase_is_bracketed_whole_in_the_snippet
      doc = make_document(source: @open, urn: "urn:d:1")
      make_passage(doc, urn: "urn:d:1:1", sequence: 0, language: "eng",
                        text: "The Tathāgata knows. Just as the guide conjured up a miraculous city for beings.")
      rebuild!

      snippet = search('"conjured up a miraculous city"').first.snippet
      assert_includes snippet, "⟪conjured up a miraculous city⟫"
      refute_includes snippet, "T[a]"
    end

    # A suffix pattern used to reach the literal-quoting retry and come back
    # as a whole-word search for the bare stem (*λογια → λογια). The word
    # index cannot answer it, so every word-search entry point refuses it
    # in plain words — never a silent rewrite.
    def test_suffix_pattern_is_refused_never_rewritten
      doc = make_document(source: @open, urn: "urn:d:1")
      make_passage(doc, urn: "urn:d:1:1", text: "τὰ λόγια Κυρίου", sequence: 0)
      make_passage(doc, urn: "urn:d:1:2", text: "περὶ θεολογίας", sequence: 1)
      rebuild!
      searcher = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext)

      error = assert_raises(Nabu::Query::Pattern::Unsupported) { searcher.run("*λογία") }
      assert_includes error.message, "suffix pattern"
      assert_raises(Nabu::Query::Pattern::Unsupported) { searcher.count("*λογία") }
      assert_raises(Nabu::Query::Pattern::Unsupported) { searcher.run_scan("*λογ*", lang: "grc") }
      assert_raises(Nabu::Query::Pattern::Unsupported) { searcher.run("λ?για", exact: true) }
      assert_equal ["urn:d:1:2"], search("θεολογ*").map(&:urn), "the trailing-* prefix still searches"
    end

    def test_accented_query_matches_the_accented_passage
      doc = make_document(source: @open, urn: "urn:d:1")
      make_passage(doc, urn: "urn:d:1:1", text: "μῆνιν ἄειδε θεά", sequence: 0)
      rebuild!

      results = search("μῆνιν")
      assert_equal 1, results.size
      assert_equal "urn:d:1:1", results.first.urn
      # The pristine (accented) text is returned for display, not the folded form.
      assert_equal "μῆνιν ἄειδε θεά", results.first.text
    end

    # The fold-both-sides proof: a passage stored WITH polytonic accents is found
    # by an UNACCENTED query, because index and query pass the same fold.
    def test_unaccented_query_matches_the_accented_passage
      doc = make_document(source: @open, urn: "urn:d:1")
      make_passage(doc, urn: "urn:d:1:1", text: "μῆνιν ἄειδε θεά", sequence: 0)
      rebuild!

      results = search("μηνιν")
      assert_equal 1, results.size
      assert_equal "urn:d:1:1", results.first.urn
    end

    # -- per-language fold-both-sides (P6-4) ---------------------------------

    # Greek final sigma: the passage ends the word in ς, the doc-side fold
    # stores σ, and BOTH query spellings find it (the grc query variant folds
    # ς→σ; the accented spelling additionally proves marks + sigma compose).
    def test_final_sigma_query_spellings_both_match
      doc = make_document(source: @open, urn: "urn:d:1")
      make_passage(doc, urn: "urn:d:1:1", text: "ἄρχε δ’ ἀοιδῆς", sequence: 0)
      rebuild!

      assert_equal %w[urn:d:1:1], search("αοιδησ").map(&:urn), "internal-sigma spelling"
      assert_equal %w[urn:d:1:1], search("ἀοιδῆς").map(&:urn), "accented final-sigma spelling"
    end

    # Latin v/u and j/i: the document keeps the editor's spelling in text,
    # folds to u/i in the search form, and both query spellings find it.
    def test_latin_v_u_and_j_i_query_spellings_both_match
      doc = make_document(source: @open, urn: "urn:d:1", language: "lat")
      make_passage(doc, urn: "urn:d:1:1", sequence: 0, language: "lat", text: "Arma virumque iustitiamque")
      rebuild!

      assert_equal %w[urn:d:1:1], search("virumque").map(&:urn), "v spelling"
      assert_equal %w[urn:d:1:1], search("uirumque").map(&:urn), "u spelling"
      assert_equal %w[urn:d:1:1], search("justitiamque").map(&:urn), "j spelling"
      assert_equal %w[urn:d:1:1], search("iustitiamque").map(&:urn), "i spelling"
    end

    # THE union regression: Gothic (generic fold, j is a real letter) must not
    # be broken by the lat j→i query variant — the generic variant still
    # matches because the variants are ORed.
    def test_gothic_j_words_stay_findable_despite_the_latin_query_variant
      doc = make_document(source: @open, urn: "urn:d:1", language: "got")
      make_passage(doc, urn: "urn:d:1:1", text: "jah qiþands", sequence: 0, language: "got")
      rebuild!

      assert_equal %w[urn:d:1:1], search("jah").map(&:urn)
      assert_equal %w[urn:d:1:1], search("Jah").map(&:urn)
    end

    # OCS: real TOROT titlo (U+0483) strips at the boundary; the bare query
    # and the titlo-carrying query both find the passage.
    def test_ocs_titlo_query_spellings_both_match
      doc = make_document(source: @open, urn: "urn:d:1", language: "chu")
      make_passage(doc, urn: "urn:d:1:1", text: "дх҃омь ст҃ъꙇмь", sequence: 0, language: "chu")
      rebuild!

      assert_equal %w[urn:d:1:1], search("дхомь").map(&:urn), "bare spelling"
      assert_equal %w[urn:d:1:1], search("дх҃омь").map(&:urn), "titlo spelling"
    end

    # -- cross-script neutralization (P27-2) ---------------------------------

    # OWNER REPRO (2026-07-18b), pinned end to end: `search vъsta` returned
    # damaskini's Latin-diplomatic hits, `search въста` the Cyrillic shelves'
    # — disjoint sets for the same word. Either spelling must now return the
    # UNION of both shelves.
    def test_slavic_query_spellings_return_the_union_of_both_scripts
      latin = make_document(source: @open, urn: "urn:d:dam", title: "Damaskini", language: "bul")
      make_passage(latin, urn: "urn:d:dam:1", text: "i vъsta petka", sequence: 0, language: "bul")
      cyrillic = make_document(source: @open, urn: "urn:d:zogr", title: "Zographensis", language: "chu")
      make_passage(cyrillic, urn: "urn:d:zogr:1", text: "и въста мариꙗ", sequence: 0, language: "chu")
      rebuild!

      union = %w[urn:d:dam:1 urn:d:zogr:1]
      assert_equal union, search("vъsta").map(&:urn).sort, "Latin-diplomatic spelling reaches both shelves"
      assert_equal union, search("въста").map(&:urn).sort, "Cyrillic spelling reaches both shelves"
    end

    # OWNER REPRO (2026-07-18a), pinned end to end: the Devanagari spelling
    # (as nabu's own reflex render prints it) and the IAST spelling find the
    # same passages — SARIT-style Devanagari and DCS-style IAST alike.
    def test_devanagari_and_iast_query_spellings_find_both_script_shelves
      deva = make_document(source: @open, urn: "urn:d:sarit", title: "Sarit", language: "san-Deva")
      make_passage(deva, urn: "urn:d:sarit:1", text: "धर्मन् इति", sequence: 0, language: "san-Deva")
      iast = make_document(source: @open, urn: "urn:d:dcs", title: "DCS", language: "san")
      make_passage(iast, urn: "urn:d:dcs:1", text: "dharman iti", sequence: 0, language: "san")
      rebuild!

      union = %w[urn:d:dcs:1 urn:d:sarit:1]
      assert_equal union, search("धर्मन्").map(&:urn).sort, "the pasted reflex-render form finds its passages"
      assert_equal union, search("dharman").map(&:urn).sort, "the IAST spelling finds the same set"
    end

    # P37-2, the §9 symmetry proof end to end: kanripo/cbeta store traditional
    # 說, Japanese-transmitted editions write the z-variant 説, a modern typist
    # types simplified 说 — all three query spellings must find the one stored
    # passage, because document AND query fold to the same traditional
    # skeleton (Nabu::Hani, derived from held Unihan variant data).
    def test_han_variant_query_spellings_find_the_traditional_lzh_passage
      doc = make_document(source: @open, urn: "urn:d:kr", title: "Lunyu", language: "lzh")
      make_passage(doc, urn: "urn:d:kr:1", text: "不亦說乎，不亦樂乎", sequence: 0, language: "lzh")
      rebuild!

      %w[不亦說乎 不亦説乎 不亦说乎].each do |spelling|
        assert_equal ["urn:d:kr:1"], search(spelling).map(&:urn),
                     "#{spelling} must fold to the stored traditional skeleton"
      end
    end

    # P38-r1: --exact is the glyph-literal escape hatch. The default fold makes
    # 說/説/说 one skeleton (above); --exact keeps only passages whose STORED
    # text carries the query glyph-for-glyph. The lzh passage stores 說, so
    # --exact 說 finds it while --exact 説 (a candidate under the fold) does not.
    def test_exact_keeps_only_the_glyph_literal_hit_among_folded_candidates
      doc = make_document(source: @open, urn: "urn:d:kr", title: "Lunyu", language: "lzh")
      make_passage(doc, urn: "urn:d:kr:1", text: "不亦說乎，不亦樂乎", sequence: 0, language: "lzh")
      rebuild!

      assert_equal ["urn:d:kr:1"], search("不亦說乎", exact: true).map(&:urn),
                   "the stored glyph 說 matches --exact"
      assert_empty search("不亦説乎", exact: true),
                   "説 is a fold candidate but not the stored glyph — --exact drops it"
      assert_equal ["urn:d:kr:1"], search("不亦説乎").map(&:urn),
                   "without --exact the z-variant still finds the passage"
    end

    # The Japanese reform-merge escape hatch: the default finds 弁 by a 辨 query
    # (the admitted merge); --exact tells them apart.
    def test_exact_distinguishes_an_admitted_japanese_merge
      doc = make_document(source: @open, urn: "urn:d:jp", title: "Ben", language: "jpn")
      make_passage(doc, urn: "urn:d:jp:1", text: "弁論", sequence: 0, language: "jpn")
      rebuild!

      assert_equal ["urn:d:jp:1"], search("辨論").map(&:urn),
                   "the default fold reaches the shinjitai 弁 from a kyūjitai 辨 query"
      assert_equal ["urn:d:jp:1"], search("弁論", exact: true).map(&:urn),
                   "--exact matches the stored shinjitai glyph"
      assert_empty search("辨論", exact: true),
                   "辨 is a merged old form, not the stored glyph — --exact drops it"
    end

    # -- --exact --limit semantics (P39-r3, Defect 1) -------------------------
    # Owner ruling 2026-07-22: "he will understand --limit as the number of
    # ultimate hits to display." The old code fetched limit×10 FOLDED candidates
    # then post-filtered, so --limit was an internal pool size — a literal hit
    # ranked past the first pool was invisible. The scan now paginates until
    # +limit+ VERIFIED hits accumulate.

    # 11 single-glyph 學 passages (fold candidates for 学, but NOT literal 学)
    # each rank as a 1-token document; one longer passage DOES store a
    # space-delimited literal 学 and, being many tokens, ranks last (bm25 favors
    # short docs). With limit 1 the literal hit sits at candidate rank 12, past
    # the first page-of-10. The old code returned empty; the scan paginates to it.
    def test_exact_limit_paginates_past_a_full_page_of_rejected_candidates
      doc = make_document(source: @open, urn: "urn:d:jp", title: "Ben", language: "jpn")
      11.times do |i|
        make_passage(doc, urn: "urn:d:jp:trad:#{i}", text: "學", sequence: i, language: "jpn")
      end
      # 学 is its own token (space-delimited); the extra tokens lengthen the doc
      # so bm25 ranks it last, beyond the first candidate page.
      make_passage(doc, urn: "urn:d:jp:lit", text: "学 天 地 人 山 川 海 空 雨 風 火",
                        sequence: 99, language: "jpn")
      rebuild!

      assert_equal ["urn:d:jp:lit"], search("学", lang: "jpn", exact: true, limit: 1).map(&:urn),
                   "the literal hit past the first candidate page is found (was empty pre-P39-r3)"
    end

    # The candidates are ranked once: each OFFSET page ranked every match
    # again (bm25 scores them all before its LIMIT), so a scan to its
    # ceiling of 5,000 read 25 ranks — 6–10 s for λόγος under --lang lat on
    # the live index.
    def test_exact_candidates_are_ranked_in_one_read
      doc = make_document(source: @open, urn: "urn:d:jp", title: "Ben", language: "jpn")
      11.times { |i| make_passage(doc, urn: "urn:d:jp:trad:#{i}", text: "學", sequence: i, language: "jpn") }
      make_passage(doc, urn: "urn:d:jp:lit", text: "学 天 地 人 山 川 海 空 雨 風 火", sequence: 99, language: "jpn")
      rebuild!
      ranked = []
      @fulltext.loggers << Logger.new(StringIO.new).tap do |logger|
        logger.formatter = proc { |_, _, _, message| ranked << message if message.include?("bm25") }
      end
      searcher = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext)
      assert_equal ["urn:d:jp:lit"], searcher.run("学", exact: true, limit: 1).map(&:urn)
      assert_equal 1, ranked.size, "one ranked read for the whole scan"
    end

    # --exact under a language: the language rides in the MATCH, so the
    # candidates are the language's own (λόγος under --lang lat answered 0
    # of 3, its window filled with Greek candidates the catalogue then
    # dropped).
    def test_exact_under_a_language_reads_that_languages_candidates
      seed_window_exhausting_corpus
      searcher = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext)
      results = searcher.run("arma", lang: "grc", exact: true, limit: 1, scan_ceiling: 10)
      assert_equal %w[urn:d:grc:1], results.map(&:urn), "the Greek row past ten Latin candidates"
      assert_nil searcher.incomplete_hint
      assert_equal %w[urn:d:grc:1], searcher.run("arma", lang: "grc", word: true, limit: 1, scan_ceiling: 10).map(&:urn)
    end

    # --limit is a true display cap: more literal matches exist than the limit,
    # so exactly +limit+ come back.
    def test_exact_limit_caps_the_displayed_hits
      doc = make_document(source: @open, urn: "urn:d:jp", title: "Ben", language: "jpn")
      3.times do |i|
        make_passage(doc, urn: "urn:d:jp:#{i}", text: "学", sequence: i, language: "jpn")
      end
      rebuild!

      assert_equal 2, search("学", lang: "jpn", exact: true, limit: 2).size,
                   "--limit N means up to N displayed hits, not an internal pool size"
    end

    # The scan-ceiling honesty guard (P35): a fold-heavy query with no literal
    # hit must terminate AND announce that the scan was truncated.
    def test_exact_scan_ceiling_truncation_announces_itself
      searcher = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext)
      doc = make_document(source: @open, urn: "urn:d:jp", title: "Ben", language: "jpn")
      12.times do |i|
        make_passage(doc, urn: "urn:d:jp:#{i}", text: "學", sequence: i, language: "jpn")
      end
      rebuild!

      # ceiling 10 == one page-of-10 for limit 1; page 1 verifies nothing and
      # the scan stops at the ceiling with candidates still unscanned.
      results = searcher.run("学", lang: "jpn", exact: true, limit: 1, scan_ceiling: 10)
      assert_empty results, "no passage stores the literal 学"
      assert_match(/scanned the first 10 fold candidates/, searcher.incomplete_hint,
                   "a ceiling-truncated scan announces what it did not check")
      refute_match(/raise --limit/, searcher.incomplete_hint.to_s,
                   "the old 'raise --limit to search deeper' note is wrong under the new semantics")
    end

    # An exact scan that reaches stream exhaustion before the ceiling is an
    # honest complete answer — no truncation hint, and the short page says
    # it holds every match (the completed-walk rule).
    def test_exact_exhausted_scan_carries_no_truncation_hint
      searcher = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext)
      doc = make_document(source: @open, urn: "urn:d:jp", title: "Ben", language: "jpn")
      make_passage(doc, urn: "urn:d:jp:1", text: "学", sequence: 0, language: "jpn")
      make_passage(doc, urn: "urn:d:jp:2", text: "學", sequence: 1, language: "jpn")
      rebuild!

      results = searcher.run("学", lang: "jpn", exact: true, limit: 20, scan_ceiling: 10)
      assert_equal ["urn:d:jp:1"], results.map(&:urn), "the one literal hit is found"
      assert_equal Nabu::Query::CatalogJoin::WALK_COMPLETE_NOTE, searcher.incomplete_hint,
                   "the whole stream was scanned — this page is complete and says so"
    end

    # P39-r3: the snippet is a window of the STORED text, not the folded index
    # form. An unaccented query still marks the accented stored spelling — the
    # fold LOCATES the match (μηνιν → μῆνιν) but never REPLACES the glyphs.
    def test_snippet_marks_the_match_in_the_stored_text
      doc = make_document(source: @open, urn: "urn:d:1")
      make_passage(doc, urn: "urn:d:1:1", text: "μῆνιν ἄειδε θεά", sequence: 0)
      rebuild!

      snippet = search("μηνιν").first.snippet
      assert_includes snippet, "⟪μῆνιν⟫", "the stored (accented) spelling is marked, not the fold"
      refute_includes snippet, "μηνιν", "the accent-stripped fold form is never shown"
    end

    # The Japanese defect (P39-r3): the fold's canonical is a traditional or even
    # archaic skeleton (学→學, だ→た, 一→弌), so the FTS snippet() showed glyphs the
    # passage never held. The stored-text snippet shows what the source actually
    # stored, whether the query was folded or --exact.
    # (Whole-token queries: FTS tokenizes a spaceless CJK/kana run as ONE token,
    # so the fixtures make the queried glyph its own token — punctuation- or
    # space-delimited — rather than relying on sub-token matching.)
    def test_snippet_shows_the_stored_cjk_glyph_not_the_fold_skeleton
      doc = make_document(source: @open, urn: "urn:d:jp", title: "Rongo", language: "jpn")
      make_passage(doc, urn: "urn:d:jp:1", text: "学問。天下", sequence: 0, language: "jpn")
      rebuild!

      folded = search("学問", lang: "jpn").first.snippet
      assert_includes folded, "⟪学問⟫", "the stored shinjitai glyphs are shown"
      refute_includes folded, "學", "the traditional fold skeleton is never shown"

      exact = search("学問", lang: "jpn", exact: true).first.snippet
      assert_includes exact, "⟪学問⟫", "--exact marks the stored glyphs literally"
      refute_includes exact, "學"
    end

    # Kana voicing marks are stripped by the diacritic fold (だ→た, で→て); the
    # snippet must restore the voiced stored kana.
    def test_snippet_restores_voiced_kana
      doc = make_document(source: @open, urn: "urn:d:kana", language: "jpn")
      make_passage(doc, urn: "urn:d:kana:1", text: "これは だめ", sequence: 0, language: "jpn")
      rebuild!

      snippet = search("だめ", lang: "jpn").first.snippet
      assert_includes snippet, "⟪だめ⟫", "the voiced kana is shown as stored"
      refute_includes snippet, "た", "the devoiced fold form is never shown"
    end

    # The fold's canonical for some CJK is an ARCHAIC z-variant (一→弌); the
    # stored snippet shows the ordinary stored glyph.
    def test_snippet_shows_the_stored_glyph_not_the_archaic_canonical
      doc = make_document(source: @open, urn: "urn:d:ichi", language: "jpn")
      make_passage(doc, urn: "urn:d:ichi:1", text: "一 二 三", sequence: 0, language: "jpn")
      rebuild!

      snippet = search("一", lang: "jpn").first.snippet
      assert_includes snippet, "⟪一⟫", "the stored glyph is shown"
      refute_includes snippet, "弌", "the archaic fold canonical is never shown"
    end

    # -- --word: whole-word matching (P40-w) ---------------------------------

    # The headline case: --exact is a glyph-literal SUBSTRING, so ἦ finds the ἦ
    # buried in ἦμαρ; --word bounds it to a whole word. Both passages carry the
    # glyph ἦ (one standalone, one only inside ἦμαρ — the standalone word there
    # is ἤ, a DIFFERENT glyph, so it is what pulls the passage into the folded
    # candidate set), so --exact returns both; --exact --word keeps only the one
    # where ἦ stands as its own word.
    def test_word_with_exact_keeps_only_the_whole_word_not_a_fragment
      doc = make_document(source: @open, urn: "urn:d:grc")
      make_passage(doc, urn: "urn:d:grc:whole", text: "ἦ μὲν οὖν", sequence: 0)
      make_passage(doc, urn: "urn:d:grc:frag", text: "ἦμαρ ἤ", sequence: 1)
      rebuild!

      assert_equal %w[urn:d:grc:frag urn:d:grc:whole],
                   search("ἦ", exact: true).map(&:urn).sort,
                   "--exact is a substring: the glyph ἦ is present in both passages"
      assert_equal %w[urn:d:grc:whole], search("ἦ", exact: true, word: true).map(&:urn),
                   "--word drops the passage where ἦ only sits inside ἦμαρ"
    end

    # Word boundaries are start/end of text and non-letters (whitespace AND
    # punctuation), by Unicode property — not an ASCII assumption.
    def test_word_boundary_is_punctuation_or_edge
      doc = make_document(source: @open, urn: "urn:d:grc")
      make_passage(doc, urn: "urn:d:grc:comma", text: "τόδε, ἦ.", sequence: 0) # flanked by space + period
      make_passage(doc, urn: "urn:d:grc:end", text: "ὅς ἐστιν ἦ", sequence: 1) # at end of text
      rebuild!

      assert_equal %w[urn:d:grc:comma urn:d:grc:end],
                   search("ἦ", exact: true, word: true).map(&:urn).sort,
                   "a whole word ends at punctuation or the edge, not only at whitespace"
    end

    # --word composes with the plain fold, and a combining mark is word-INTERNAL:
    # μᾱ́τηρ carries a combining acute (U+0301 on ᾱ that NFC cannot precompose),
    # yet the unaccented query still lands on it as one whole word, and the
    # snippet brackets the pristine spelling.
    def test_word_composes_with_the_fold_over_a_combining_mark_word
      doc = make_document(source: @open, urn: "urn:d:grc")
      make_passage(doc, urn: "urn:d:grc:1", text: "μᾱ́τηρ ἐστίν", sequence: 0)
      rebuild!

      result = search("ματηρ", word: true).first
      refute_nil result, "the accent-stripped query finds the combining-mark-bearing word"
      assert_includes result.snippet, "⟪μᾱ́τηρ⟫", "the whole word is bracketed in its stored spelling"
    end

    # Spaceless scripts have no word boundaries: --word on a Han or kana query is
    # REFUSED loudly (never silently degraded) — the refusal points at --exact.
    def test_word_refuses_spaceless_cjk_and_kana
      msg = "word boundaries are not defined for spaceless CJK text — use --exact for glyph-literal matching"
      assert_equal msg, Nabu::Query::Search.word_refusal_for("学問"), "Han is refused"
      assert_equal msg, Nabu::Query::Search.word_refusal_for("だめ"), "kana is refused"
      assert_nil Nabu::Query::Search.word_refusal_for("λόγος"), "alphabetic Greek is fine"
      assert_nil Nabu::Query::Search.word_refusal_for("한국어"), "Hangul is space-delimited — allowed"

      error = assert_raises(Nabu::Error) { search("学", word: true) }
      assert_equal msg, error.message, "run refuses a spaceless --word query at the library boundary"
    end

    # -- NFC-exempt (hbo/arc) --exact matching, AT MATCH TIME (P40-w item 3) ---

    # Real WLC bytes (Ruth 1:1 בִּימֵי): the dagesh U+05BC precedes the hiriq
    # U+05B4, which is NOT NFC — canonical order swaps them (Normalize's own
    # exemption test pins refute unicode_normalized?). hbo is stored byte-
    # verbatim, so a query typed in canonical order would miss the raw stored
    # bytes if only the query were NFC-folded. --exact NFCs BOTH sides at match
    # time, so it finds the passage; storage and the stored-byte snippet are
    # untouched.
    def test_exact_matches_nfc_divergent_hbo_mark_order
      wlc = "בִּימֵי֙" # בִּימֵי, dagesh-before-hiriq (non-NFC)
      refute wlc.unicode_normalized?(:nfc), "the fixture really is a divergent Masoretic order"
      doc = make_document(source: @open, urn: "urn:d:hbo", language: "hbo")
      make_passage(doc, urn: "urn:d:hbo:1", text: wlc, sequence: 0, language: "hbo")
      rebuild!

      canonical = Nabu::Normalize.nfc(wlc) # a modern query typed in canonical order
      result = search(canonical, exact: true).first
      refute_nil result, "NFC-both matching reconciles the divergent mark order at match time"
      assert_equal "urn:d:hbo:1", result.urn
      assert_equal wlc, result.text, "storage is untouched — the pristine Masoretic bytes"
      assert_includes result.snippet, "⟪#{wlc}⟫", "the snippet shows the STORED (non-NFC) byte order"
      refute result.snippet.unicode_normalized?(:nfc), "display is untouched — never NFC-reordered"
    end

    def test_language_filter_excludes_other_languages
      grc = make_document(source: @open, urn: "urn:d:grc", language: "grc")
      make_passage(grc, urn: "urn:d:grc:1", text: "aurora", sequence: 0, language: "grc")
      lat = make_document(source: @open, urn: "urn:d:lat", language: "lat")
      make_passage(lat, urn: "urn:d:lat:1", text: "aurora", sequence: 0, language: "lat")
      rebuild!

      results = search("aurora", lang: "lat")
      assert_equal %w[urn:d:lat:1], results.map(&:urn)
    end

    def test_license_filter_is_exact_class
      open_doc = make_document(source: @open, urn: "urn:d:open")
      make_passage(open_doc, urn: "urn:d:open:1", text: "libertas", sequence: 0)
      nc_doc = make_document(source: @nc, urn: "urn:d:nc")
      make_passage(nc_doc, urn: "urn:d:nc:1", text: "libertas", sequence: 0)
      rebuild!

      assert_equal %w[urn:d:open:1], search("libertas", license: "open").map(&:urn)
      assert_equal %w[urn:d:nc:1], search("libertas", license: "nc").map(&:urn)
    end

    # --source SLUG (P22-1): scope hits to one source; composes with the
    # other catalog-side filters.
    def test_source_filter_scopes_to_one_source
      open_doc = make_document(source: @open, urn: "urn:d:open")
      make_passage(open_doc, urn: "urn:d:open:1", text: "libertas", sequence: 0)
      nc_doc = make_document(source: @nc, urn: "urn:d:nc")
      make_passage(nc_doc, urn: "urn:d:nc:1", text: "libertas", sequence: 0)
      rebuild!

      assert_equal %w[urn:d:nc:1], search("libertas", source: "nc").map(&:urn)
      assert_equal %w[urn:d:nc:1], search("libertas", source: "nc", license: "nc").map(&:urn)
      assert_empty search("libertas", source: "nc", license: "open"), "filters compose"
    end

    # --axis (P37-8): the membership filter is the multi-source generalization
    # of --source — an axis expands to member slugs and hits are scoped to
    # `slug IN (...)`. An empty list is no filter; it AND-composes with every
    # other catalog-side filter.
    def test_sources_membership_filter_scopes_hits
      open_doc = make_document(source: @open, urn: "urn:d:open")
      make_passage(open_doc, urn: "urn:d:open:1", text: "libertas", sequence: 0)
      nc_doc = make_document(source: @nc, urn: "urn:d:nc")
      make_passage(nc_doc, urn: "urn:d:nc:1", text: "libertas", sequence: 0)
      rebuild!

      assert_equal %w[urn:d:nc:1 urn:d:open:1], search("libertas", sources: %w[open nc]).map(&:urn).sort
      assert_equal %w[urn:d:nc:1], search("libertas", sources: %w[nc]).map(&:urn)
      assert_equal %w[urn:d:nc:1 urn:d:open:1], search("libertas", sources: []).map(&:urn).sort,
                   "an empty membership list is no filter"
      assert_empty search("libertas", sources: %w[nc], source: "open"),
                   "the axis filter AND-composes with the single --source"
    end

    # P81-3 rewrote this P37-8 pin: the membership filter used to be
    # catalog-side and ARMED the P35-6 hint when the inner window starved.
    # On the current index shape it rides IN the MATCH, so the same seed now
    # FINDS the beyond-the-window row and needs no hint; the historical
    # catalog-side behavior stays pinned against the downgraded index.
    def test_sources_membership_filter_reaches_past_the_window_it_used_to_starve_on
      searcher = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext)
      open_doc = make_document(source: @open, urn: "urn:d:open")
      # Ten open rows fill the limit×10 inner window; the one nc row the axis
      # filter wants sits beyond it.
      10.times { |i| make_passage(open_doc, urn: "urn:d:open:#{i}", text: "aurora", sequence: i) }
      nc_doc = make_document(source: @nc, urn: "urn:d:nc")
      make_passage(nc_doc, urn: "urn:d:nc:1", text: "aurora", sequence: 0)
      rebuild!

      page = searcher.run("aurora", sources: %w[nc], limit: 1)
      assert_equal %w[urn:d:nc:1], page.map(&:urn), "the in-MATCH axis filter fills the page"
      assert_nil searcher.incomplete_hint, "an in-MATCH filter cannot starve the window"

      downgrade_index!
      walked = searcher_on_downgraded_index.run("aurora", sources: %w[nc], limit: 1)
      assert_equal %w[urn:d:nc:1], walked.map(&:urn),
                   "the pre-P81-3 catalog-side path starves its window, and the filtered walk completes it"
      assert_nil searcher_on_downgraded_index.incomplete_hint, "the walk saw every match"
    end

    # A fresh searcher after downgrade_index! — the column feature-detect is
    # memoized per instance, so the pre-rebuild path needs its own.
    def searcher_on_downgraded_index
      @searcher_on_downgraded_index ||= Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext)
    end

    # -- P57-4: --lect, the resolution-level filter ----------------------------

    def lects
      @lects ||= Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects"),
                                  overrides_path: File.join(Nabu::Config::PROJECT_ROOT, "config",
                                                            "lect_overrides.yml"))
    end

    def search_with_lects(query, **)
      Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext, lects: lects).run(query, **)
    end

    def test_lect_filter_matches_a_bare_anchor_prefix
      lat = Nabu::Store::Source.create(slug: "perseus-latin", name: "Perseus Latin",
                                       adapter_class: "TestAdapter", license_class: "open")
      med = make_document(source: lat, urn: "urn:d:lamed", language: "la-med")
      make_passage(med, urn: "urn:d:lamed:1", text: "libertas", sequence: 0, language: "la-med")
      grc_doc = make_document(source: @open, urn: "urn:d:grc", language: "grc")
      make_passage(grc_doc, urn: "urn:d:grc:1", text: "libertas", sequence: 0, language: "grc")
      rebuild!

      # la-med resolves via the universal codemap to lat:med — under the
      # lat anchor; --lect lat matches ANY stage under it (prefix semantics).
      assert_equal %w[urn:d:lamed:1], search_with_lects("libertas", lect: "lat").map(&:urn)
    end

    def test_lect_filter_stage_prefix_is_exact_not_a_sibling_stage
      lat = Nabu::Store::Source.create(slug: "perseus-latin", name: "Perseus Latin",
                                       adapter_class: "TestAdapter", license_class: "open")
      med = make_document(source: lat, urn: "urn:d:lamed", language: "la-med")
      make_passage(med, urn: "urn:d:lamed:1", text: "libertas", sequence: 0, language: "la-med")
      cla = make_document(source: lat, urn: "urn:d:lacla", language: "lat")
      make_passage(cla, urn: "urn:d:lacla:1", text: "libertas", sequence: 0, language: "lat")
      rebuild!

      # --lect lat:med matches lat:med only — lat's own bare/unstaged rows
      # (a DIFFERENT, less-specific lect) are excluded.
      assert_equal %w[urn:d:lamed:1], search_with_lects("libertas", lect: "lat:med").map(&:urn)
    end

    # P60-0: the ~script axis rides prefix semantics like every other axis —
    # --lect san matches san~latn (more specific, under the anchor);
    # --lect san~latn is exact; a sibling stage never matches through it.
    def test_lect_filter_script_axis_prefix_semantics
      registry = YAML.safe_load_file(File.join(Nabu::TestSupport.fixtures("nabu-lects"), "lects.yml"))
      scripted = Nabu::Lects.new(anchors: registry.fetch("anchors"), scripts: registry.fetch("scripts"),
                                 codemap: { "san-tst" => "san~latn" })
      src = Nabu::Store::Source.create(slug: "gretil-tst", name: "Gretil test",
                                       adapter_class: "TestAdapter", license_class: "open")
      doc = make_document(source: src, urn: "urn:d:sanlatn", language: "san-tst")
      make_passage(doc, urn: "urn:d:sanlatn:1", text: "libertas", sequence: 0, language: "san-tst")
      rebuild!

      run = lambda { |target|
        Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext, lects: scripted)
                           .run("libertas", lect: target).map(&:urn)
      }
      assert_equal %w[urn:d:sanlatn:1], run.call("san"), "the anchor prefix matches through ~"
      assert_equal %w[urn:d:sanlatn:1], run.call("san~latn"), "the exact script-qualified lect"
      assert_empty run.call("san:ved"), "a stage the resolution does not carry never matches"
    end

    def test_lect_filter_matches_a_variety_under_a_stage_prefix
      lat = Nabu::Store::Source.create(slug: "perseus-latin", name: "Perseus Latin",
                                       adapter_class: "TestAdapter", license_class: "open")
      ecc = make_document(source: lat, urn: "urn:d:laecc", language: "la-ecc")
      make_passage(ecc, urn: "urn:d:laecc:1", text: "libertas", sequence: 0, language: "la-ecc")
      rebuild!

      # la-ecc resolves via the codemap to lat/ecc (a VARIETY, no stage) —
      # --lect lat still matches it (anything under the lat anchor);
      # --lect lat:med does NOT (ecc is not under med).
      assert_equal %w[urn:d:laecc:1], search_with_lects("libertas", lect: "lat").map(&:urn)
      assert_empty search_with_lects("libertas", lect: "lat:med")
    end

    # The class-doc pin: a source-specific override changes which lect a
    # code resolves to. derom's la-vul -> roa:pro (a DIFFERENT anchor than
    # the universal codemap's lat/vul default).
    def test_lect_filter_is_a_per_source_resolution_not_a_stored_code_filter
      derom = Nabu::Store::Source.create(slug: "derom", name: "DÉRom",
                                         adapter_class: "TestAdapter", license_class: "nc")
      other = Nabu::Store::Source.create(slug: "some-other-source", name: "Other",
                                         adapter_class: "TestAdapter", license_class: "open")
      derom_doc = make_document(source: derom, urn: "urn:d:derom", language: "la-vul")
      make_passage(derom_doc, urn: "urn:d:derom:1", text: "lactem", sequence: 0, language: "la-vul")
      other_doc = make_document(source: other, urn: "urn:d:other", language: "la-vul")
      make_passage(other_doc, urn: "urn:d:other:1", text: "lactem", sequence: 0, language: "la-vul")
      rebuild!

      assert_equal %w[urn:d:derom:1], search_with_lects("lactem", lect: "roa").map(&:urn),
                   "derom's la-vul resolves to roa:pro via the ratified override"
      assert_equal %w[urn:d:other:1], search_with_lects("lactem", lect: "lat").map(&:urn),
                   "the SAME stored code from a different source keeps the universal default (lat/vul)"
    end

    def test_lect_filter_composes_with_other_filters
      lat = Nabu::Store::Source.create(slug: "perseus-latin", name: "Perseus Latin",
                                       adapter_class: "TestAdapter", license_class: "nc")
      med = make_document(source: lat, urn: "urn:d:lamed", language: "la-med")
      make_passage(med, urn: "urn:d:lamed:1", text: "libertas", sequence: 0, language: "la-med")
      rebuild!

      assert_equal %w[urn:d:lamed:1], search_with_lects("libertas", lect: "lat", license: "nc").map(&:urn)
      assert_empty search_with_lects("libertas", lect: "lat", license: "open")
    end

    # -- P58-4: the materialized lect facet becomes the query path ----------

    # Per-DOCUMENT journal rulings cannot be expressed as (language, source)
    # pairs — once a materialization exists, --lect reads the facet: branch
    # one (facet row under the target), branch two (bare code matches AND no
    # facet row — the "no row means identity" invariant).
    def test_lect_filter_reads_the_materialized_facet_at_document_grain
      lat = Nabu::Store::Source.create(slug: "perseus-latin", name: "Perseus Latin",
                                       adapter_class: "TestAdapter", license_class: "open")
      plautus = make_document(source: lat, urn: "urn:d:plautus", language: "lat")
      make_passage(plautus, urn: "urn:d:plautus:1", text: "libertas", sequence: 0, language: "lat")
      cicero = make_document(source: lat, urn: "urn:d:cicero", language: "lat")
      make_passage(cicero, urn: "urn:d:cicero:1", text: "libertas", sequence: 0, language: "lat")
      rebuild!
      overlay = { "urn:d:plautus" => { "lat" => "lat:arch" } }
      registry = Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects"), overlay: overlay)
      Nabu::Store::LectFacets.rebuild!(catalog: @catalog, registry: registry)

      searcher = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext, lects: registry)
      assert_equal %w[urn:d:plautus:1], searcher.run("libertas", lect: "lat:arch").map(&:urn),
                   "the per-document ruling is the filter — same code, same source, different lect"
      assert_equal %w[urn:d:cicero:1 urn:d:plautus:1], searcher.run("libertas", lect: "lat").map(&:urn).sort,
                   "the bare-anchor prefix matches the ruled doc (branch one) AND the identity doc (branch two)"
    end

    def test_lect_filter_facet_path_excludes_documents_materialized_out_of_the_anchor
      derom = Nabu::Store::Source.create(slug: "derom", name: "DÉRom",
                                         adapter_class: "TestAdapter", license_class: "nc")
      doc = make_document(source: derom, urn: "urn:d:derom", language: "la-vul")
      make_passage(doc, urn: "urn:d:derom:1", text: "lactem", sequence: 0, language: "la-vul")
      rebuild!
      Nabu::Store::LectFacets.rebuild!(catalog: @catalog, registry: lects)

      searcher = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext, lects: lects)
      assert_equal %w[urn:d:derom:1], searcher.run("lactem", lect: "roa").map(&:urn),
                   "the ratified derom override rides the facet row"
      assert_empty searcher.run("lactem", lect: "lat"),
                   "la-vul under derom is roa:pro — the facet row moves it OUT of lat, and branch two " \
                   "cannot re-admit it (a facet row exists)"
    end

    def test_lect_filter_composes_with_a_term_less_browse
      lat = Nabu::Store::Source.create(slug: "perseus-latin", name: "Perseus Latin",
                                       adapter_class: "TestAdapter", license_class: "open")
      med = make_document(source: lat, urn: "urn:d:lamed", language: "la-med")
      make_passage(med, urn: "urn:d:lamed:1", text: "libertas", sequence: 0, language: "la-med")
      grc_doc = make_document(source: @open, urn: "urn:d:grc", language: "grc")
      make_passage(grc_doc, urn: "urn:d:grc:1", text: "aurora", sequence: 0, language: "grc")
      rebuild!

      browser = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext, lects: lects)
      assert_equal %w[urn:d:lamed:1], browser.browse(lect: "lat").map(&:urn),
                   "browse's term-less LEGALITY is a CLI-seam rule (class doc) — the library filters as given"
    end

    # lects: nil is FORCED here (not the :auto default) so the assertion
    # never depends on whether this box happens to have canonical/nabu-lects
    # synced — the absence case, deterministically.
    def test_lect_filter_without_lects_raises_naming_the_module
      searcher = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext, lects: nil)
      error = assert_raises(Nabu::Error) { searcher.run("libertas", lect: "lat") }
      assert_match(/nabu-lects module not synced/, error.message)
    end

    # A document on an "open" source with an "nc" override must filter as nc and
    # report license_class "nc" (P1-3 override wins over source class).
    def test_license_override_wins_over_source_class
      doc = make_document(source: @open, urn: "urn:d:1", license_override: "nc")
      make_passage(doc, urn: "urn:d:1:1", text: "libertas", sequence: 0)
      rebuild!

      assert_empty search("libertas", license: "open"), "override demotes it out of open"
      results = search("libertas", license: "nc")
      assert_equal %w[urn:d:1:1], results.map(&:urn)
      assert_equal "nc", results.first.license_class
    end

    def test_withdrawn_passage_is_excluded
      doc = make_document(source: @open, urn: "urn:d:1")
      make_passage(doc, urn: "urn:d:1:1", text: "libertas", sequence: 0)
      make_passage(doc, urn: "urn:d:1:2", text: "libertas", sequence: 1, withdrawn: true)
      rebuild!

      assert_equal %w[urn:d:1:1], search("libertas").map(&:urn)
    end

    def test_limit_caps_the_result_count
      doc = make_document(source: @open, urn: "urn:d:1")
      5.times { |i| make_passage(doc, urn: "urn:d:1:#{i}", text: "aurora", sequence: i) }
      rebuild!

      assert_equal 3, search("aurora", limit: 3).size
    end

    # bm25 ranks a passage matching the term more times above one matching it
    # once. Asserted by rank position, not an exact score.
    def test_ranks_denser_matches_first
      doc = make_document(source: @open, urn: "urn:d:1")
      make_passage(doc, urn: "urn:d:1:one", text: "aurora nox dies", sequence: 0)
      make_passage(doc, urn: "urn:d:1:many", text: "aurora aurora aurora", sequence: 1)
      rebuild!

      assert_equal "urn:d:1:many", search("aurora").first.urn
    end

    def test_no_match_returns_empty
      doc = make_document(source: @open, urn: "urn:d:1")
      make_passage(doc, urn: "urn:d:1:1", text: "aurora", sequence: 0)
      rebuild!

      assert_empty search("nonexistentword")
    end

    # Regression (found live, P5-5): the health golden replay must be
    # ranking-independent. With a urn: filter the expected passage is found
    # even when it would rank below the limit among many denser matches.
    def test_urn_filter_finds_a_passage_regardless_of_rank
      doc = make_document(source: @open, urn: "urn:d:1")
      25.times { |i| make_passage(doc, urn: "urn:d:1:noise#{i}", text: "aurora aurora aurora", sequence: i) }
      make_passage(doc, urn: "urn:d:1:target", text: "sola aurora inter multa", sequence: 25)
      rebuild!

      refute_includes search("aurora", limit: 10).map(&:urn), "urn:d:1:target",
                      "precondition: the target ranks below the page without the filter"
      assert_equal %w[urn:d:1:target], search("aurora", limit: 1, urn: "urn:d:1:target").map(&:urn)
      assert_empty search("nonexistentword", urn: "urn:d:1:target"),
                   "the urn filter still requires the query to match"
    end

    # -- the timeline filter (P15-2) ----------------------------------

    def dated(urn, text, not_before, not_after, place: nil, ref: nil)
      doc = make_document(source: @open, urn: urn)
      make_passage(doc, urn: "#{urn}:1", text: text, sequence: 1, language: "grc")
      @catalog[:document_axes].insert(
        document_id: doc.id, not_before: not_before, not_after: not_after,
        precision: "x", place_name: place, place_ref: ref, axis_source: "hgv"
      )
    end

    def test_from_to_filter_uses_interval_overlap
      dated("urn:a", "στρατηγος", -113, -113)  # 113 BCE point
      dated("urn:b", "στρατηγος", 591, 602)    # 6th–7th c. CE
      dated("urn:c", "στρατηγος", -30, 14)     # 30 BCE – 14 CE
      rebuild!
      # -300..-30 overlaps a (-113) and c (starts -30); NOT b.
      assert_equal %w[urn:a:1 urn:c:1], search("στρατηγος", from: -300, to: -30).map(&:urn).sort
      # A window ending at 40 BCE misses c (starts 30 BCE) — the boundary case.
      assert_equal %w[urn:a:1], search("στρατηγος", from: -300, to: -40).map(&:urn).sort
      assert_equal %w[urn:b:1], search("στρατηγος", from: 500).map(&:urn).sort
    end

    def test_open_ended_timeline_row_survives_a_from_filter
      dated("urn:a", "στρατηγος", nil, -257) # notAfter-only → not_before is −∞
      rebuild!
      # A NULL not_after would silently drop this row from a --to query; a NULL
      # not_before must NOT drop it from a --from query below its known bound.
      assert_equal %w[urn:a:1], search("στρατηγος", from: -400).map(&:urn)
      assert_empty search("στρατηγος", from: -100), "row is entirely before 100 BCE"
    end

    # A date with only an upper bound ("not after 325 CE", the Patrologia
    # Graeca's patristic texts) matches a window only when the window reaches
    # that known bound: it is read at the bound, never as an interval
    # reaching back to −∞ that every earlier window overlaps.
    def test_a_lower_open_date_matches_only_a_window_reaching_its_known_bound
      dated("urn:pg", "στρατηγος", nil, 325)
      rebuild!
      assert_empty search("στρατηγος", from: -500, to: -300), "325 CE lies after a 500–300 BCE window"
      assert_empty search("στρατηγος", to: -300), "an open --to window still ends before 325 CE"
      assert_empty search("στρατηγος", from: 400), "325 CE lies before the window"
      assert_equal %w[urn:pg:1], search("στρατηγος", from: 300, to: 400).map(&:urn)
      assert_equal %w[urn:pg:1], search("στρατηγος", from: -500).map(&:urn), "the window reaches 325"
      assert_equal %w[urn:pg:1], search("στρατηγος", to: 325).map(&:urn), "the boundary year is inside"
    end

    def test_an_upper_open_date_matches_only_a_window_reaching_its_known_bound
      dated("urn:hum", "στρατηγος", 1500, nil)
      rebuild!
      assert_empty search("στρατηγος", from: 1400, to: 1450), "1500 lies after the window"
      assert_empty search("στρατηγος", from: 1600), "an open --from window starts after 1500"
      assert_equal %w[urn:hum:1], search("στρατηγος", from: 1400, to: 1600).map(&:urn)
      assert_equal %w[urn:hum:1], search("στρατηγος", to: 1600).map(&:urn)
      assert_equal %w[urn:hum:1], search("στρατηγος", from: 1500).map(&:urn), "the boundary year is inside"
    end

    def test_a_closed_interval_still_matches_by_overlap
      dated("urn:range", "στρατηγος", -400, 100)
      rebuild!
      assert_equal %w[urn:range:1], search("στρατηγος", from: -300, to: -200).map(&:urn)
      assert_equal %w[urn:range:1], search("στρατηγος", to: -350).map(&:urn)
    end

    def test_the_date_basis_window_reads_an_open_bound_the_same_way
      dated("urn:pg", "στρατηγος", nil, 325)
      rebuild!
      assert_empty search("στρατηγος", from: -500, to: -300, date_basis: ["artifact"])
      assert_equal %w[urn:pg:1], search("στρατηγος", from: 300, to: 400, date_basis: ["artifact"]).map(&:urn)
    end

    def test_place_filter_is_a_case_insensitive_like
      dated("urn:a", "στρατηγος", -113, -113, place: "Oxyrhynchus")
      dated("urn:b", "στρατηγος", -30, 14, place: "Arsinoites")
      rebuild!
      assert_equal %w[urn:a:1], search("στρατηγος", place: "oxyrhynch%").map(&:urn)
      assert_equal %w[urn:a:1], search("στρατηγος", place: "Oxyrhynchus").map(&:urn)
    end

    # -- identity-aware --place (P75 C-1) ------------------------------------

    def test_place_mint_filter_matches_the_identity_in_any_spelling
      dated("urn:a", "στρατηγος", -113, -113, ref: "https://www.trismegistos.org/place/2810")
      dated("urn:b", "στρατηγος", -30, 14, ref: "tm:2810 pleiades:912855")
      dated("urn:c", "στρατηγος", -30, 14, ref: "https://www.trismegistos.org/place/28100")
      rebuild!
      assert_equal %w[urn:a:1 urn:b:1], search("στρατηγος", place: "tm:2810").map(&:urn).sort,
                   "URL and mint spellings both match; 28100 never substring-matches 2810"
    end

    def test_place_name_resolution_composes_ref_and_name_recall
      girsu = Nabu::Pleiades::Place.new(id: "GIR", title: "Girsu", lat: 31.56, lon: 46.18,
                                        place_types: [], time_periods: [])
      Nabu::Store::PlaceIndex.derive!(@catalog, places: [girsu], gazetteer: "cigs")
      dated("urn:ref", "στρατηγος", -2100, -2000, ref: "cigs:GIR")
      dated("urn:name", "στρατηγος", -2100, -2000, place: "Girsu")
      dated("urn:other", "στρατηγος", -2100, -2000, place: "Umma", ref: "cigs:UMM")
      rebuild!
      assert_equal %w[urn:name:1 urn:ref:1], search("στρατηγος", place: "girsu").map(&:urn).sort,
                   "a resolved name matches BOTH the identity refs and the name-LIKE lane"
    end

    def test_place_note_names_the_lane_that_answered
      dated("urn:a", "στρατηγος", -113, -113, ref: "tm:2810")
      rebuild!
      searcher = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext)

      searcher.run("στρατηγος", place: "tm:2810")
      assert_equal "place: tm:2810 (identity refs)", searcher.place_note

      searcher.run("στρατηγος", place: "Atlantis")
      assert_equal "place: \"Atlantis\" has no registered identity — name-LIKE lane",
                   searcher.place_note

      searcher.run("στρατηγος", place: "oxyrhynch%")
      assert_nil searcher.place_note, "an explicit LIKE pattern asked for the historical lane — silent"

      searcher.run("στρατηγος")
      assert_nil searcher.place_note, "reset between runs"
    end

    def test_place_filter_expands_through_the_crosswalk
      @catalog[:place_crosswalk].insert(source: "t", gazetteer_a: "cigs", id_a: "GIR",
                                        gazetteer_b: "tm", id_b: "2810")
      dated("urn:tm", "στρατηγος", -2100, -2000, ref: "https://www.trismegistos.org/place/2810")
      rebuild!
      assert_equal %w[urn:tm:1], search("στρατηγος", place: "cigs:GIR").map(&:urn),
                   "an equivalence-linked ref answers for the queried identity"
    end

    def test_undated_documents_fall_out_under_a_date_filter
      make_passage(make_document(source: @open, urn: "urn:undated"),
                   urn: "urn:undated:1", text: "στρατηγος", sequence: 1, language: "grc")
      dated("urn:a", "στρατηγος", -113, -113)
      rebuild!
      assert_equal %w[urn:a:1], search("στρατηγος", from: -400, to: 100).map(&:urn),
                   "no timeline row → absent under an active date filter"
      assert_equal 2, search("στρατηγος").map(&:urn).size, "both visible without a date filter"
    end

    # -- the --date-basis filter (P122-1) ------------------------------------

    # One document with one passage and the given axis rows:
    # [not_before, not_after, date_class, extra columns].
    def classed(urn, rows, text: "στρατηγος")
      doc = make_document(source: @open, urn: urn)
      make_passage(doc, urn: "#{urn}:1", text: text, sequence: 1, language: "grc")
      rows.each do |not_before, not_after, klass, extra|
        @catalog[:document_axes].insert({ document_id: doc.id, not_before: not_before, not_after: not_after,
                                          precision: "x", axis_source: "t", date_class: klass }
                                        .merge(extra || {}))
      end
    end

    # -- document first (the walk and the count) ------------------------------

    # Under a document-grain filter a posting page is narrowed by each
    # passage's document before the full probe: the answer is the one the
    # full probe gives over every candidate, and only the passages of
    # passing documents reach it.
    def seed_many(urn, count, rows)
      doc = make_document(source: @open, urn: urn)
      count.times { |i| make_passage(doc, urn: "#{urn}:#{i}", text: "στρατηγος #{i}", sequence: i, language: "grc") }
      rows.each do |not_before, not_after, place|
        @catalog[:document_axes].insert(document_id: doc.id, not_before: not_before, not_after: not_after,
                                        precision: "x", axis_source: "hgv", place_name: place)
      end
    end

    def seed_document_first
      seed_many("urn:oxy", 150, [[150, 160, "Oxyrhynchos"]])
      seed_many("urn:ars", 150, [[150, 160, "Arsinoites"]])
      seed_many("urn:early", 150, [[-300, -250, "Oxyrhynchos"]])
      seed_many("urn:undated", 30, [[nil, nil, "Oxyrhynchos"]])
      rebuild!
    end

    def probed_ids
      probed = []
      original = Nabu::Query::Search.instance_method(:id_probe)
      Nabu::Query::Search.send(:define_method, :id_probe) do |ids, **filters|
        probed.concat(ids)
        original.bind_call(self, ids, **filters)
      end
      yield
      probed
    ensure
      Nabu::Query::Search.send(:define_method, :id_probe, original)
    end

    def test_document_first_counts_and_walks_only_passing_documents
      seed_document_first
      query = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext)
      total = nil
      probed = probed_ids { total = query.count("στρατηγος", from: 101, to: 200, place: "oxyrhynch%") }

      assert_equal 180, total, "150 dated Oxyrhynchite passages and 30 honest-undated ones"
      assert_equal 180, probed.size, "the Arsinoite and early passages never reach the full probe"
      assert_equal 330, query.count("στρατηγος", from: 101, to: 200), "a window alone: oxy, ars and the undated"
      urns = query.run("στρατηγος", from: 101, to: 200, place: "oxyrhynch%", limit: 200).map(&:urn)
      assert_equal 180, urns.size
      assert(urns.all? { |urn| urn.start_with?("urn:oxy:", "urn:undated:") })
    end

    def test_document_first_matches_the_full_probe_with_or_without_the_index
      seed_document_first
      query = -> { Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext) }
      with_index = query.call.count("στρατηγος", from: -300, to: 200, place: "oxyrhynch%")
      @catalog.alter_table(:passages) { drop_index nil, name: :passages_id_document_index }
      without = query.call.count("στρατηγος", from: -300, to: 200, place: "oxyrhynch%")

      assert_equal 330, with_index
      assert_equal with_index, without
    end

    def test_date_basis_keeps_documents_whose_primary_row_carries_the_class
      classed("urn:art", [[-113, -113, nil]])
      classed("urn:comp", [[-400, -300, "composition"]])
      classed("urn:ed", [[1890, 1890, "edition"]])
      make_passage(make_document(source: @open, urn: "urn:undated"),
                   urn: "urn:undated:1", text: "στρατηγος", sequence: 1)
      rebuild!
      assert_equal %w[urn:art:1], search("στρατηγος", date_basis: %w[artifact]).map(&:urn),
                   "a NULL class is the source's own artifact date"
      assert_equal %w[urn:comp:1 urn:ed:1],
                   search("στρατηγος", date_basis: %w[composition edition]).map(&:urn).sort
      assert_equal %w[urn:comp:1], search("στρατηγος", date_basis: "composition").map(&:urn),
                   "a comma-list string parses like the CLI flag"
      assert_equal 4, search("στρατηγος").size, "no basis, no filter"
    end

    def test_date_basis_reads_the_primary_row_not_any_row
      classed("urn:mixed", [[900, 950, nil], [-400, -300, "composition"]])
      rebuild!
      assert_equal %w[urn:mixed:1], search("στρατηγος", date_basis: %w[composition]).map(&:urn),
                   "the earliest dated row is primary"
      assert_empty search("στρατηγος", date_basis: %w[artifact]),
                   "a later artifact row is not the document's primary date"
    end

    def test_date_basis_ties_break_on_row_id
      classed("urn:tie", [[100, 200, "artifact"], [100, 300, "artifact", { axis_source: "u" }]])
      classed("urn:edtie", [[100, 200, "edition"], [100, 300, "edition"]])
      rebuild!
      assert_equal %w[urn:tie:1], search("στρατηγος", date_basis: %w[artifact], to: 250).map(&:urn),
                   "the lower id of two equal-start rows is primary — its window decides"
      assert_empty search("στρατηγος", date_basis: %w[artifact], from: 250)
    end

    # The class outranks the date: a composition date is the document's
    # primary date wherever it exists, then the source's own artifact date,
    # then a print edition's year, then a silver estimate.
    def test_date_basis_prefers_composition_then_artifact_then_edition
      classed("urn:comp", [[-500, -400, "artifact"], [-300, -200, "composition"]])
      classed("urn:ed", [[1500, 1500, "edition"], [1881, 1881, "artifact"]])
      rebuild!
      assert_equal %w[urn:comp:1], search("στρατηγος", date_basis: %w[composition]).map(&:urn),
                   "a later composition date outranks an earlier artifact date"
      assert_equal %w[urn:ed:1], search("στρατηγος", date_basis: %w[artifact]).map(&:urn),
                   "an earlier edition year never outranks the artifact date"
    end

    # The Aeneid shape: a print edition's year beside the work's composition
    # envelope. The window answers on the composition date; the edition
    # year answers only for a document with no other upstream date.
    def test_the_window_prefers_the_composition_date_over_the_edition_year
      classed("urn:aen", [[1881, 1881, "edition"], [-70, -19, "composition", { axis_source: "phi-concordance" }]])
      classed("urn:print", [[1881, 1881, "edition"]])
      rebuild!
      assert_equal %w[urn:aen:1], search("στρατηγος", to: 100).map(&:urn)
      assert_equal %w[urn:print:1], search("στρατηγος", from: 1800).map(&:urn),
                   "the edition year no longer dates a document its composition date places elsewhere"
    end

    def test_an_edition_year_still_answers_beside_a_silver_estimate
      classed("urn:x", [[1881, 1881, "edition"],
                        [100, 200, "silver", { axis_source: Nabu::Store::SilverDates::AXIS_SOURCE }]])
      rebuild!
      assert_equal %w[urn:x:1], search("στρατηγος", from: 1800).map(&:urn), "an estimate is no upstream date"
    end

    def test_a_dateless_place_row_reads_the_composition_date_not_the_edition_year
      classed("urn:p", [[1881, 1881, "edition"], [-70, -19, "composition"],
                        [nil, nil, "artifact", { place_name: "Mantua" }]])
      rebuild!
      assert_equal %w[urn:p:1], search("στρατηγος", to: 100, place: "Mantua").map(&:urn)
      assert_empty search("στρατηγος", from: 1800, place: "Mantua")
    end

    def test_date_basis_composes_with_the_window_on_the_primary_row
      classed("urn:mixed", [[900, 950, nil], [-400, -300, "composition"]])
      classed("urn:late", [[100, 200, "composition"]])
      rebuild!
      assert_equal %w[urn:mixed:1],
                   search("στρατηγος", date_basis: %w[composition], from: -500, to: -200).map(&:urn)
      assert_empty search("στρατηγος", date_basis: %w[composition], from: 900, to: 950),
                   "under a basis the window reads the primary row — the artifact row's overlap does not count"
      assert_equal %w[urn:mixed:1], search("στρατηγος", from: 900, to: 950).map(&:urn),
                   "without a basis the window keeps its any-row semantics"
    end

    def test_date_basis_skips_undated_and_passage_grain_rows_when_choosing_the_primary
      classed("urn:x", [[nil, nil, nil, { place_name: "Oxyrhynchus" }],
                        [-50, -40, nil, { passage_seq_from: 1, passage_seq_to: 2 }],
                        [100, 120, "composition"]])
      rebuild!
      assert_equal %w[urn:x:1], search("στρατηγος", date_basis: %w[composition]).map(&:urn),
                   "a place-only row and a passage-grain annal row are never the primary date"
      assert_empty search("στρατηγος", date_basis: %w[artifact])
    end

    def test_date_basis_composes_with_place
      classed("urn:a", [[-113, -113, nil, { place_name: "Oxyrhynchus" }]])
      classed("urn:b", [[-113, -113, nil, { place_name: "Arsinoites" }]])
      rebuild!
      assert_equal %w[urn:a:1], search("στρατηγος", date_basis: %w[artifact], place: "oxyrhynch%").map(&:urn)
    end

    # -- window ∧ place agreement at the document grain ----------------------

    # The letter shape: a dated main row (the sending place) plus a dateless
    # place-only role row (the receiving place).
    def letter(urn, year, sent:, received:)
      classed(urn, [[year, year, nil, { place_name: sent, axis_source: "letters" }],
                    [nil, nil, nil, { place_name: received, axis_source: "letters-received" }]])
    end

    def test_window_and_place_on_one_dated_row
      classed("urn:a", [[1640, 1640, nil, { place_name: "Danzig" }]])
      rebuild!
      assert_equal %w[urn:a:1], search("στρατηγος", from: 1600, to: 1700, place: "Danzig").map(&:urn)
      assert_empty search("στρατηγος", from: 1700, place: "Danzig"), "the one row's date misses the window"
    end

    def test_a_dateless_place_row_rides_the_documents_own_dates
      letter("urn:l", 1640, sent: "Raków", received: "Danzig")
      rebuild!
      assert_equal %w[urn:l:1], search("στρατηγος", from: 1600, to: 1700, place: "Danzig").map(&:urn),
                   "the document IS dated 1640 and IS tied to Danzig"
      assert_empty search("στρατηγος", from: 1700, place: "Danzig"),
                   "a 1640 letter received in Danzig never answers a 1700+ window"
      assert_empty search("στρατηγος", to: 1600, place: "danzig"), "nor a window closing before it"
    end

    def test_a_wholly_undated_placed_document_keeps_passing_any_window
      classed("urn:u", [[nil, nil, nil, { place_name: "Danzig" }]])
      rebuild!
      assert_equal %w[urn:u:1], search("στρατηγος", from: 1700, place: "Danzig").map(&:urn),
                   "no date evidence anywhere — the honest-undated stance"
    end

    def test_place_on_a_missed_dated_row_is_not_rescued_by_another_dated_row
      classed("urn:m", [[1640, 1640, nil, { place_name: "Danzig" }], [1750, 1750, nil, { place_name: "Kraków" }]])
      rebuild!
      assert_empty search("στρατηγος", from: 1700, place: "Danzig"),
                   "a dated row keeps its own window∧place agreement"
      assert_equal %w[urn:m:1], search("στρατηγος", from: 1700, place: "Kraków").map(&:urn)
    end

    def test_place_only_filter_keeps_its_any_row_lane
      letter("urn:l", 1640, sent: "Raków", received: "Danzig")
      rebuild!
      assert_equal %w[urn:l:1], search("στρατηγος", place: "Danzig").map(&:urn), "place alone: any row"
    end

    def test_a_window_alone_reads_the_documents_own_dates
      letter("urn:l", 1640, sent: "Raków", received: "Danzig")
      rebuild!
      assert_equal %w[urn:l:1], search("στρατηγος", from: 1600, to: 1700).map(&:urn), "the dated row fits"
      assert_empty search("στρατηγος", from: 1700),
                   "a dateless role row never answers a window its document's dates miss"
      assert_empty search("στρατηγος", to: 1600)
    end

    def test_a_window_alone_keeps_wholly_undated_documents
      classed("urn:u", [[nil, nil, nil, { place_name: "Danzig" }]])
      classed("urn:s", [[nil, nil, nil, { artifact_script: "latn" }]])
      rebuild!
      assert_equal %w[urn:s:1 urn:u:1], search("στρατηγος", from: 1700).map(&:urn).sort,
                   "no date evidence anywhere — the honest-undated stance"
    end

    def test_a_window_alone_ignores_silver_evidence_on_both_sides
      classed("urn:x", [[nil, nil, nil, { place_name: "Danzig" }],
                        [100, 200, "silver", { axis_source: Nabu::Store::SilverDates::AXIS_SOURCE }]])
      rebuild!
      assert_equal %w[urn:x:1], search("στρατηγος", from: 1700).map(&:urn),
                   "an estimate is no date evidence: the document stays honestly undated"
    end

    def test_date_basis_drives_a_term_less_browse
      classed("urn:art", [[-113, -113, nil]])
      classed("urn:comp", [[-400, -300, "composition"]])
      rebuild!
      rows = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext).browse(date_basis: %w[composition])
      assert_equal %w[urn:comp:1], rows.map(&:urn)
    end

    def test_date_basis_threads_through_scan_mode
      classed("urn:art", [[-113, -113, nil]])
      classed("urn:comp", [[-400, -300, "composition"]])
      rebuild!
      rows = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext)
                                .run_scan("στρατηγος", date_basis: %w[artifact])
      assert_equal %w[urn:art:1], rows.map(&:urn)
    end

    # -- silver estimates on the timeline (P122-1) --------------------------

    def silver(urn, not_before, not_after)
      doc_id = @catalog[:documents].where(urn: urn).get(:id)
      @catalog[:document_axes].insert(document_id: doc_id, not_before: not_before, not_after: not_after,
                                      precision: "estimate", axis_source: Nabu::Store::SilverDates::AXIS_SOURCE,
                                      date_class: Nabu::Store::SilverDates::DATE_CLASS)
    end

    def test_the_any_row_window_never_reads_silver_estimates
      classed("urn:upstream", [[-113, -113, nil]])
      classed("urn:estimated", [])
      silver("urn:estimated", -150, -100)
      silver("urn:upstream", 500, 600)
      rebuild!
      assert_equal %w[urn:upstream:1], search("στρατηγος", from: -300, to: -30).map(&:urn),
                   "an estimate never answers a filter that promises upstream dates"
      assert_empty search("στρατηγος", from: 500, to: 600), "nor does an estimate beside an upstream date"
    end

    def test_date_basis_silver_finds_exactly_the_documents_only_an_estimate_dates
      classed("urn:upstream", [[-113, -113, nil]])
      classed("urn:estimated", [])
      silver("urn:estimated", -150, -100)
      silver("urn:upstream", -900, -800) # earlier than the upstream date — still outranked
      rebuild!
      assert_equal %w[urn:estimated:1], search("στρατηγος", date_basis: %w[silver]).map(&:urn)
      assert_equal %w[urn:upstream:1], search("στρατηγος", date_basis: %w[artifact]).map(&:urn),
                   "an upstream date stays primary however early the estimate"
      assert_equal %w[urn:estimated:1],
                   search("στρατηγος", date_basis: %w[silver], from: -200, to: -120).map(&:urn),
                   "the window reads the estimate when silver is named"
      assert_empty search("στρατηγος", date_basis: %w[artifact], from: -1000, to: -700),
                   "the outranked estimate's span is not the document's date"
    end

    def test_unknown_date_basis_is_refused_naming_the_known_set
      classed("urn:art", [[-113, -113, nil]])
      rebuild!
      error = assert_raises(Nabu::Error) { search("στρατηγος", date_basis: %w[bogus]) }
      assert_match(/unknown date basis "bogus"/, error.message)
      assert_match(/artifact, attributed, composition, edition, lifetime, silver/, error.message)
    end

    # -- the --script filter (P75 C-2) ---------------------------------------

    def scripted(urn, text, lect: nil, artifact: nil)
      doc = make_document(source: @open, urn: urn)
      make_passage(doc, urn: "#{urn}:1", text: text, sequence: 1, language: "grc")
      @catalog[:document_facets].insert(document_id: doc.id, facet: "lect", value: lect) if lect
      return unless artifact

      @catalog[:document_axes].insert(document_id: doc.id, axis_source: "artifact-script",
                                      artifact_script: artifact)
    end

    def test_script_filter_matches_the_held_script_axis
      scripted("urn:a", "aurora prima", lect: "san~latn")
      scripted("urn:b", "aurora secunda", lect: "san:ved")
      rebuild!
      assert_equal %w[urn:a:1], search("aurora", script: "latn").map(&:urn),
                   "the ~script lect segment answers; a script-less lect id falls out"
    end

    def test_script_filter_matches_the_artifact_lane_too
      scripted("urn:a", "aurora prima", artifact: "ital")
      scripted("urn:b", "aurora secunda", lect: "xcg~latn")
      rebuild!
      assert_equal %w[urn:a:1], search("aurora", script: "ital").map(&:urn),
                   "the artifact-script axis answers where the held surface differs"
      assert_equal %w[urn:b:1], search("aurora", script: "latn").map(&:urn)
    end

    def test_script_filter_matches_a_script_segment_carrying_an_ortho_tail
      scripted("urn:a", "aurora prima", lect: "sux:post~xsux@etcsl")
      scripted("urn:b", "aurora secunda", lect: "sux:post")
      rebuild!
      assert_equal %w[urn:a:1], search("aurora", script: "xsux").map(&:urn)
    end

    def test_script_filter_folds_case_and_refuses_a_malformed_tag
      scripted("urn:a", "aurora prima", lect: "san~latn")
      rebuild!
      assert_equal %w[urn:a:1], search("aurora", script: "Latn").map(&:urn),
                   "input folds to the lowercase registry spelling"
      assert_raises(Nabu::Error) { search("aurora", script: "latin") }
      assert_raises(Nabu::Error) { search("aurora", script: "la%n") }
    end

    # -- the --scan mode (P75 C-10): the filter-first search -----------------
    # Owner-ruled 2026-08-12 (the Girsu report): guard-sampled search and
    # filter-first search are TWO DIFFERENT MODES — --scan walks the term's
    # postings in corpus order intersected with the filters, deterministic,
    # never sampled.

    def test_run_scan_is_deterministic_and_filter_first
      dated("urn:a", "στρατηγος κοινος", -113, -113, place: "Oxyrhynchus")
      dated("urn:b", "στρατηγος κοινος", -30, 14, place: "Arsinoites")
      dated("urn:c", "αλλος λογος", -30, 14, place: "Arsinoites")
      rebuild!
      searcher = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext)
      first = searcher.run_scan("στρατηγος", place: "Arsinoites").map(&:urn)
      assert_equal %w[urn:b:1], first, "only the filtered match answers; c has no term"
      assert_equal first, searcher.run_scan("στρατηγος", place: "Arsinoites").map(&:urn),
                   "two runs, one page — deterministic by contract"
      assert_match(/corpus-order scan/, searcher.rank_note, "the mode names itself on the page")
    end

    def test_run_scan_announces_a_ceiling_truncation
      dated("urn:a", "στρατηγος", -113, -113, place: "Oxyrhynchus")
      dated("urn:b", "στρατηγος", -30, 14, place: "Arsinoites")
      rebuild!
      searcher = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext)
      hits = searcher.run_scan("στρατηγος", place: "Arsinoites", scan_page: 1, scan_ceiling: 1)
      assert_empty hits, "the ceiling fell before the filtered match"
      assert_match(/corpus order/, searcher.incomplete_hint, "truncation is announced, never silent")
    end

    def test_guard_starved_filtered_page_is_completed_by_the_filtered_walk
      dated("urn:a", "στρατηγος", -113, -113, place: "Oxyrhynchus")
      dated("urn:b", "στρατηγος", -30, 14, place: "Arsinoites")
      rebuild!
      searcher = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext)
      page = searcher.run("στρατηγος", place: "Arsinoites", ubiquity_threshold: 1)
      assert_equal %w[urn:b:1], page.map(&:urn), "a guarded page thinned by filters is walked to completion"
      assert_match(/corpus-order walk/, searcher.rank_note, "the note says the sample was completed")
    end

    # -- the --within geo-radius filter (P75 C-9, owner ruling) ----------------------

    def located(urn, text, lat, lon)
      doc = make_document(source: @open, urn: urn)
      make_passage(doc, urn: "#{urn}:1", text: text, sequence: 1, language: "grc")
      @catalog[:document_axes].insert(document_id: doc.id, place_lat: lat, place_lon: lon,
                                      axis_source: "rundata")
    end

    def test_within_filters_by_radius_over_the_coordinates_lane
      located("urn:sigtuna", "στρατηγος", 59.62, 17.72)  # ~27 km from Uppsala
      located("urn:oslo", "στρατηγος", 59.91, 10.75)     # ~385 km
      make_passage(make_document(source: @open, urn: "urn:nowhere"),
                   urn: "urn:nowhere:1", text: "στρατηγος", sequence: 1, language: "grc")
      rebuild!
      uppsala = [59.86, 17.64]
      assert_equal %w[urn:sigtuna:1],
                   search("στρατηγος", within: [*uppsala, 50]).map(&:urn),
                   "inside the radius answers; outside and coordinate-less fall out"
      assert_equal %w[urn:oslo:1 urn:sigtuna:1],
                   search("στρατηγος", within: [*uppsala, 400]).map(&:urn).sort
    end

    def test_within_refuses_a_malformed_spec
      assert_raises(Nabu::Error) { search("στρατηγος", within: [91.0, 0.0, 10]) }
      assert_raises(Nabu::Error) { search("στρατηγος", within: [0.0, 181.0, 10]) }
      assert_raises(Nabu::Error) { search("στρατηγος", within: [0.0, 0.0, -5]) }
      assert_raises(Nabu::Error) { search("στρατηγος", within: [0.0, 0.0]) }
    end

    # -- search-by-sign (P75 C-4): the inverse of nabu signs -----------------

    def sux_doc(urn, text)
      doc = make_document(source: @open, urn: urn, language: "sux")
      make_passage(doc, urn: "#{urn}:1", text: text, sequence: 1, language: "sux")
    end

    def test_run_sign_matches_any_of_the_values_as_an_fts_or
      sux_doc("urn:sux:a", "lugal ag dumu")
      sux_doc("urn:sux:b", "e₂ aka gal")
      sux_doc("urn:sux:c", "nu banda")
      rebuild!
      searcher = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext)
      assert_equal %w[urn:sux:a:1 urn:sux:b:1],
                   searcher.run_sign(%w[ag aka aq]).map(&:urn).sort,
                   "any value matches; a text with none falls out"
    end

    def test_run_sign_folds_values_like_any_query
      sux_doc("urn:sux:a", "šar₂ gal")
      rebuild!
      searcher = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext)
      assert_equal %w[urn:sux:a:1], searcher.run_sign(["šar₂"]).map(&:urn),
                   "OSL-spelled values ride the standard query fold"
    end

    def test_run_sign_composes_the_standard_filters
      sux_doc("urn:sux:a", "lugal ag dumu")
      doc = make_document(source: @nc, urn: "urn:sux:nc", language: "sux")
      make_passage(doc, urn: "urn:sux:nc:1", text: "ag gal", sequence: 1, language: "sux")
      rebuild!
      searcher = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext)
      assert_equal %w[urn:sux:a:1], searcher.run_sign(%w[ag], license: "open").map(&:urn)
    end

    def test_run_sign_brackets_the_matched_value_in_the_snippet
      sux_doc("urn:sux:a", "lugal ag dumu")
      rebuild!
      searcher = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext)
      snippet = searcher.run_sign(%w[ag aka]).first.snippet
      assert_includes snippet, "⟪ag⟫", "the value that actually matched is bracketed"
    end

    # -- the facet filter (P17-2, document_facets) -----------------------------

    def faceted(urn, text, facets, not_before: nil, not_after: nil)
      doc = make_document(source: @open, urn: urn, language: "lat")
      make_passage(doc, urn: "#{urn}:1", text: text, sequence: 1, language: "lat")
      facets.each do |facet, (value, raw)|
        @catalog[:document_facets].insert(document_id: doc.id, facet: facet, value: value, raw: raw)
      end
      if not_before || not_after
        @catalog[:document_axes].insert(document_id: doc.id, not_before: not_before,
                                        not_after: not_after, axis_source: "edh")
      end
      doc
    end

    def test_facet_filter_matches_value_case_insensitively
      faceted("urn:e:1", "dis manibus", { "genre" => %w[epitaph titsep] })
      faceted("urn:e:2", "dis manibus", { "genre" => ["votive inscription", "titsac"] })
      rebuild!
      assert_equal %w[urn:e:1:1], search("manibus", facets: { "genre" => "Epitaph" }).map(&:urn)
      assert_equal %w[urn:e:2:1], search("manibus", facets: { "genre" => "votive%" }).map(&:urn)
    end

    # P99-3: the kind facet filters by FAMILY — a head matches
    # itself and every sub under it (funerary ⊇ funerary/epitaph), a
    # head/sub narrows exactly, and the honesty buckets (unmapped,
    # unknown) are first-class filters. Identity semantics: kind
    # matching reads value only, never raw (--type keeps the raw lane).
    def test_kind_filter_matches_the_head_family
      faceted("urn:k:1", "dis manibus", { "kind" => ["funerary/epitaph", "sepulcralis"] })
      faceted("urn:k:2", "dis manibus", { "kind" => %w[funerary tombstone] })
      faceted("urn:k:3", "dis manibus", { "kind" => %w[legal Legal] })
      rebuild!
      assert_equal %w[urn:k:1:1 urn:k:2:1],
                   search("manibus", facets: { "kind" => "funerary" }).map(&:urn).sort,
                   "a head matches itself AND its subs"
      assert_equal %w[urn:k:1:1],
                   search("manibus", facets: { "kind" => "funerary/epitaph" }).map(&:urn),
                   "a head/sub narrows exactly"
      assert_empty search("manibus", facets: { "kind" => "sepulcralis" }),
                   "kind matches value identity, never the raw column"
    end

    def test_kind_filter_serves_the_honesty_buckets
      faceted("urn:k:4", "dis manibus", { "kind" => %w[unmapped cetera] })
      rebuild!
      assert_equal %w[urn:k:4:1],
                   search("manibus", facets: { "kind" => "unmapped" }).map(&:urn),
                   "the curation worklist is a first-class query"
    end

    def test_facet_filter_matches_the_raw_code_too
      faceted("urn:e:1", "dis manibus", { "genre" => ["epitaph", "titsep?"] })
      rebuild!
      assert_equal %w[urn:e:1:1], search("manibus", facets: { "genre" => "titsep?" }).map(&:urn),
                   "the raw code (certainty rider included) is queryable"
    end

    def test_facet_filters_compose_with_each_other_and_the_timeline
      faceted("urn:e:1", "dis manibus",
              { "genre" => %w[epitaph titsep], "province" => ["Pannonia inferior", "PaI"] },
              not_before: 101, not_after: 200)
      faceted("urn:e:2", "dis manibus",
              { "genre" => %w[epitaph titsep], "province" => %w[Britannia Bri] },
              not_before: 101, not_after: 200)
      faceted("urn:e:3", "dis manibus",
              { "genre" => %w[epitaph titsep], "province" => ["Pannonia inferior", "PaI"] },
              not_before: 301, not_after: 400)
      rebuild!
      hits = search("manibus", facets: { "genre" => "epitaph", "province" => "pannonia%" },
                               from: 101, to: 200)
      assert_equal %w[urn:e:1:1], hits.map(&:urn),
                   "genre AND province AND the date window must all hold"
    end

    def test_unfaceted_documents_fall_out_under_a_facet_filter
      make_passage(make_document(source: @open, urn: "urn:plain", language: "lat"),
                   urn: "urn:plain:1", text: "dis manibus", sequence: 1, language: "lat")
      faceted("urn:e:1", "dis manibus", { "genre" => %w[epitaph titsep] })
      rebuild!
      assert_equal %w[urn:e:1:1], search("manibus", facets: { "genre" => "epitaph" }).map(&:urn),
                   "no facet row → absent under an active facet filter"
      assert_equal 2, search("manibus").size, "both visible without a facet filter"
    end

    # -- the passage-grain facets (passage_facet_values + passage_facets) ----
    # A facet NAME is one axis across both grains: the filter reads the
    # document facet rows AND the passage facet pairs carrying that name,
    # so a passage claim narrows to the very passage that carries it.

    def tag_passage(passage, facet, value, ref: nil)
      source_id = @catalog[:documents].where(id: passage.document_id).get(:source_id)
      value_id = @catalog[:passage_facet_values].where(source_id: source_id, facet: facet, value: value, ref: ref)
                                                .get(:id) ||
                 @catalog[:passage_facet_values].insert(source_id: source_id, facet: facet, value: value, ref: ref)
      @catalog[:passage_facets].insert(value_id: value_id, passage_id: passage.id)
    end

    def article_volume
      doc = make_document(source: @open, urn: "urn:s:1", language: "lat")
      [make_passage(doc, urn: "urn:s:1:1", text: "rex obiit", sequence: 1, language: "lat"),
       make_passage(doc, urn: "urn:s:1:2", text: "rex regnat", sequence: 2, language: "lat")]
    end

    def test_passage_facet_filter_narrows_to_the_tagged_passage
      died, reigns = article_volume
      tag_passage(died, "subject", "왕실-의식(儀式)")
      tag_passage(died, "subject", "인물(人物)")
      tag_passage(reigns, "subject", "왕실-국왕(國王)")
      rebuild!
      assert_equal %w[urn:s:1:1], search("rex", facets: { "subject" => "인물(人物)" }).map(&:urn),
                   "the sibling article in the same volume does not inherit the claim"
      assert_equal %w[urn:s:1:1 urn:s:1:2],
                   search("rex", facets: { "subject" => "왕실-%" }).map(&:urn).sort,
                   "LIKE patterns pass through (the --type semantics)"
      assert_empty search("rex", facets: { "subject" => "군사%" })
    end

    def test_passage_facet_filter_matches_the_authority_ref_too
      died, = article_volume
      tag_passage(died, "person", "李昰應", ref: "kh:PER_0001")
      rebuild!
      assert_equal %w[urn:s:1:1], search("rex", facets: { "person" => "kh:PER_0001" }).map(&:urn)
      assert_equal %w[urn:s:1:1], search("rex", facets: { "person" => "李昰應" }).map(&:urn)
    end

    def test_a_facet_name_reaches_both_grains
      faceted("urn:e:1", "rex epitaph", { "genre" => %w[epitaph titsep] })
      _, reigns = article_volume
      tag_passage(reigns, "genre", "epitaph")
      rebuild!
      assert_equal %w[urn:e:1:1 urn:s:1:2],
                   search("rex", facets: { "genre" => "epitaph" }).map(&:urn).sort,
                   "the document-faceted inscription AND the passage-tagged article"
    end

    def test_passage_and_document_facets_compose
      faceted("urn:e:1", "rex epitaph", { "genre" => %w[epitaph titsep] })
      inscription = @catalog[:passages].where(urn: "urn:e:1:1").first
      tag_passage(Nabu::Store::Passage[inscription[:id]], "subject", "인물(人物)")
      died, = article_volume
      tag_passage(died, "subject", "인물(人物)")
      rebuild!
      assert_equal %w[urn:e:1:1],
                   search("rex", facets: { "genre" => "epitaph", "subject" => "인물%" }).map(&:urn)
    end

    def test_browse_lists_by_a_passage_facet_alone
      died, reigns = article_volume
      tag_passage(died, "subject", "인물(人物)")
      tag_passage(reigns, "subject", "왕실-국왕(國王)")
      rebuild!
      assert_equal %w[urn:s:1:2], browse(facets: { "subject" => "왕실-국왕(國王)" }).map(&:urn)
    end

    def test_an_unknown_facet_name_matches_nothing
      article_volume
      rebuild!
      assert_empty search("rex", facets: { "nonesuch" => "x" })
    end

    # -- the loans facet (P34-2 — the P17-1 promise: per-passage loan-code
    # counts already ride annotations["loans"]; the facet READS them, no
    # reparse, no extra table) ---------------------------------------------

    # A passage whose annotations carry the P17-1 loans shape, written with
    # the loader's own serializer (ContentHash.canonical_json), so the test
    # pins the read side of the stored contract.
    def loaned(urn, text, loans, language: "cop")
      doc = make_document(source: @open, urn: urn, language: language)
      Nabu::Store::Passage.create(
        document_id: doc.id, urn: "#{urn}:1", sequence: 1, language: language,
        text: text, text_normalized: Nabu::Normalize.search_form(text, language: language),
        annotations_json: Nabu::Store::ContentHash.canonical_json(
          { "tokens" => [], "loans" => loans }
        ),
        content_sha_raw: "x", revision: 1
      )
      doc
    end

    def test_loans_filter_keeps_only_passages_carrying_the_code
      loaned("urn:c:1", "ⲡⲛⲟⲩⲧⲉ ⲁⲅⲁⲑⲟⲥ", { "grc" => 2 })
      loaned("urn:c:2", "ⲡⲛⲟⲩⲧⲉ ⲥⲁⲃⲃⲁⲧⲟⲛ", { "hbo" => 1 })
      rebuild!
      assert_equal %w[urn:c:1:1], search("ⲡⲛⲟⲩⲧⲉ", loans: "grc").map(&:urn)
      assert_equal %w[urn:c:2:1], search("ⲡⲛⲟⲩⲧⲉ", loans: "hbo").map(&:urn)
      assert_equal 2, search("ⲡⲛⲟⲩⲧⲉ").size, "both visible without a loans filter"
    end

    def test_loans_filter_matches_verbatim_codes_case_insensitively
      # Unknown upstream language names pass through verbatim ("Akkadian");
      # the filter matches them case-insensitively, the house facet rule.
      loaned("urn:c:1", "ⲡⲛⲟⲩⲧⲉ", { "Akkadian" => 1 })
      rebuild!
      assert_equal %w[urn:c:1:1], search("ⲡⲛⲟⲩⲧⲉ", loans: "akkadian").map(&:urn)
      assert_equal %w[urn:c:1:1], search("ⲡⲛⲟⲩⲧⲉ", loans: "Akkadian").map(&:urn)
    end

    def test_loanless_passages_fall_out_under_a_loans_filter
      # No loans key at all (the parser omits the empty hash) AND a passage
      # whose text mentions "loans" but has no loans annotation — the JSON
      # probe must not be fooled by a substring.
      doc = make_document(source: @open, urn: "urn:plain", language: "eng")
      make_passage(doc, urn: "urn:plain:1", text: "loans of the temple", sequence: 1, language: "eng")
      loaned("urn:c:1", "loans of the temple", { "grc" => 1 }, language: "eng")
      rebuild!
      assert_equal %w[urn:c:1:1], search("loans temple", loans: "grc").map(&:urn),
                   "a loans-free passage falls out, even when its text says 'loans'"
    end

    def test_unknown_loan_code_is_an_honest_absence
      loaned("urn:c:1", "ⲡⲛⲟⲩⲧⲉ", { "grc" => 2 })
      rebuild!
      assert_empty search("ⲡⲛⲟⲩⲧⲉ", loans: "xyz"), "an unattested code finds nothing, never errors"
    end

    def test_loans_filter_composes_with_lang
      loaned("urn:c:1", "ⲡⲛⲟⲩⲧⲉ ⲁⲅⲁⲑⲟⲥ", { "grc" => 1 }, language: "cop")
      loaned("urn:c:2", "ⲡⲛⲟⲩⲧⲉ ⲁⲅⲁⲑⲟⲥ", { "grc" => 1 }, language: "eng")
      rebuild!
      assert_equal %w[urn:c:1:1], search("ⲡⲛⲟⲩⲧⲉ", loans: "grc", lang: "cop").map(&:urn)
    end

    # -- the exhausted-inner-window honesty hint (P35-6, dev-loop §6b) --------
    # The P34 gate repro: the limit×INNER_LIMIT_FACTOR FTS window fills with
    # rows a catalog-side filter then rejects, so the page comes back short
    # (or empty) while matches exist beyond the window. The result semantics
    # stay as they are — but the surface must SAY the page may be incomplete.
    # (P42-3: --lang left this class — it rides in the MATCH on the current
    # index shape, so these pins exercise the still-catalog-side filters;
    # the historical lang starvation pin lives on in the downgraded-index
    # test below.)

    # Ten short Latin rows outrank (bm25 penalizes length) one longer Greek
    # row on the nc source; limit 1 makes the inner window exactly 10, so
    # the Greek match sits beyond it and a catalog-side filter (license,
    # source — or lang on a pre-P42-3 index) empties the page.
    def seed_window_exhausting_corpus(lat_rows: 10)
      lat = make_document(source: @open, urn: "urn:d:lat", language: "lat")
      lat_rows.times do |i|
        make_passage(lat, urn: "urn:d:lat:#{i}", text: "arma virumque cano", sequence: i, language: "lat")
      end
      grc = make_document(source: @nc, urn: "urn:d:grc", language: "grc")
      make_passage(grc, urn: "urn:d:grc:1", sequence: 0, language: "grc",
                        text: "arma sits far down the rank because this passage carries many more words than the rest")
      rebuild!
    end

    def test_exhausted_inner_window_under_filters_reports_the_incomplete_page
      seed_window_exhausting_corpus

      query = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext)
      query.whole_window_cap = 0 # the window of ten, as on a library past the whole-window bound
      results = query.run("arma", license: "nc", limit: 1)
      assert_equal %w[urn:d:grc:1], results.map(&:urn),
                   "the inner window holds only filter-rejected rows (the P34 gate repro); the " \
                   "filtered walk reaches the match beyond it"
      assert_nil query.incomplete_hint, "the walk saw every match — no hint"
      assert_match(/filters thinned the ranked window/, query.rank_note, "the page says how it was filled")
    end

    # Under the whole-window bound the ranked window holds every match: the
    # filtered page is read from it, no walk — the page is the
    # truth (on the live library "in the beginning was the word" quoted:
    # 825 holders, 816 in the printed books, the walk 0.6 s of 3 s).
    def test_a_window_holding_every_match_needs_no_walk
      seed_window_exhausting_corpus

      query = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext)
      results = query.run("arma", license: "nc", limit: 1, walk_ceiling: 3)
      assert_equal %w[urn:d:grc:1], results.map(&:urn), "the eleven matches are all in the window"
      assert_nil query.rank_note, "a full page needs no word on how it was filled"
      assert_nil query.incomplete_hint

      assert_empty query.run("arma", license: "attribution", limit: 1, walk_ceiling: 3)
      assert_equal Nabu::Query::Search::WHOLE_WINDOW_NOTE, query.rank_note, "the emptied page says how it was read"
      assert_nil query.incomplete_hint, "every match was read: the empty page is the truth"
    end

    # A match set the catalog-side filters leave wholly unseen needs no
    # rank: bm25 counts the holders of every word of the query, and on the
    # live index "of" (16 million holders) was 2.1 s of the 2.9 s answer
    # to "Of Mans First Disobedience" in the core library, whose 1,281
    # matches are all in the printed books. The page, the notes and the
    # walk are what the ranked window gave; only the rank is not read.
    def test_a_match_set_the_filters_leave_unseen_is_not_ranked
      seed_window_exhausting_corpus
      ranked = []
      @fulltext.loggers << Logger.new(StringIO.new).tap do |logger|
        logger.formatter = proc { |_, _, _, message| ranked << message if message.include?("bm25") }
      end

      query = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext)
      assert_empty query.run("arma", license: "attribution", limit: 1, walk_ceiling: 3)
      assert_equal Nabu::Query::Search::WHOLE_WINDOW_NOTE, query.rank_note
      assert_nil query.incomplete_hint

      query.whole_window_cap = 0 # the window of ten: exhausted, the walk completes it
      assert_empty query.run("arma", license: "attribution", limit: 1)
      assert_equal Nabu::Query::Search::WALK_NOTE, query.rank_note
      assert_nil query.incomplete_hint
      assert_empty ranked, "no match is seen: nothing to rank"

      assert_equal %w[urn:d:grc:1], query.run("arma", license: "nc", limit: 1).map(&:urn)
      refute_empty ranked, "a match the filters keep is ranked as before"
    end

    # A query of common words with few matches is ranked outside the
    # index (Query::Bm25Replay): "Of Mans First Disobedience" in the print
    # tier spent 2.1 s in bm25 counting the holders of "of". The page is
    # the page the index's rank gives.
    def test_a_query_of_common_words_is_ranked_outside_the_index_with_the_same_page
      seed_window_exhausting_corpus
      plain = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext)
      replayed = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext)
      replayed.bm25_replay = Nabu::Query::Bm25Replay.new(catalog: @catalog, fulltext: @fulltext, floor: 0)
      ranked = []
      @fulltext.loggers << Logger.new(StringIO.new).tap do |logger|
        logger.formatter = proc { |_, _, _, message| ranked << message if message.include?("bm25") }
      end

      cases = [["arma", { limit: 3 }], ["arma cano", { limit: 20 }], ["arma", { license: "nc", limit: 1 }]]
      cases.each do |query, options|
        ranked.clear
        expected = plain.run(query, **options).map(&:urn)
        refute_empty ranked, "the plain searcher ranks in the index"
        ranked.clear
        assert_equal expected, replayed.run(query, **options).map(&:urn), "#{query} #{options}"
        assert_empty ranked, "the replay reads no bm25"
      end

      # Latin's fold variants are ORed in the MATCH (virumque | uirumque):
      # not plain words, so the index ranks it.
      ranked.clear
      assert_equal plain.run("arma virumque", limit: 2).map(&:urn), replayed.run("arma virumque", limit: 2).map(&:urn)
      refute_empty ranked
    end

    def test_exhausted_inner_window_with_a_cut_walk_reports_the_bound
      seed_window_exhausting_corpus

      query = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext)
      query.whole_window_cap = 0
      assert_empty query.run("arma", license: "nc", limit: 1, walk_ceiling: 3)
      assert_match(/--scan walks every match/, query.incomplete_hint,
                   "an empty page over a cut walk must announce itself")
    end

    def test_unexhausted_window_under_filters_is_an_honest_empty
      seed_window_exhausting_corpus(lat_rows: 3)

      query = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext)
      results = query.run("arma", place: "nowhere%", limit: 1)
      assert_empty results
      assert_nil query.incomplete_hint, "the window held every match — this empty is the truth"
    end

    def test_full_page_or_no_filters_carries_no_hint
      seed_window_exhausting_corpus

      query = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext)
      refute_empty query.run("arma", limit: 1)
      assert_nil query.incomplete_hint, "no catalog-side filter was active — the page is honest"

      refute_empty query.run("arma", lang: "lat", limit: 1)
      assert_nil query.incomplete_hint, "a full page under filters needs no hint"
    end

    # -- the ubiquitous-term guard (P42-2) ------------------------------------
    # MEASURED (P41 scale review, 62.8M passages): `ORDER BY rank` scores
    # EVERY matching row before LIMIT, so a term in a large fraction of the
    # corpus (الله) took ~10s while rare terms took 0.27s. Above a df
    # threshold the ranked path is skipped and the page comes in CORPUS
    # (rowid) order, announced via #rank_note. Below the threshold the
    # behavior is byte-identical to before the guard.

    # Four sparse rows, then one DENSE row (bm25 would rank it first). df=5
    # crosses a threshold of 2: the page must come back in corpus order —
    # dense row LAST — with the honest note armed.
    def seed_ubiquity_corpus
      doc = make_document(source: @open, urn: "urn:d:1", language: "lat")
      4.times do |i|
        make_passage(doc, urn: "urn:d:1:#{i}", text: "aurora nox #{i}", sequence: i, language: "lat")
      end
      make_passage(doc, urn: "urn:d:1:dense", text: "aurora aurora aurora", sequence: 4, language: "lat")
      rebuild!
    end

    def test_ubiquitous_term_serves_a_sampled_page_in_corpus_order_and_announces_it
      seed_ubiquity_corpus
      searcher = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext)

      # A fixture-scale posting list is sampled exhaustively (the attempt
      # budget dwarfs it), so the full match set comes back — presented in
      # corpus (passage-id) order, dense row last, never bm25-led.
      results = searcher.run("aurora", ubiquity_threshold: 2)
      assert_equal %w[urn:d:1:0 urn:d:1:1 urn:d:1:2 urn:d:1:3 urn:d:1:dense],
                   results.map(&:urn),
                   "above the df threshold the page is a corpus-order-presented sample — the dense row no longer leads"
      assert_equal Nabu::Query::Search::RANK_SKIP_NOTE, searcher.rank_note,
                   "skipping the rank must be announced, never silent"
      assert_includes results.first.snippet, "⟪aurora⟫",
                      "the guarded path still builds the stored-text snippet"
    end

    # A quoted phrase is its own candidate set: "of the" (millions of
    # holders on the live index) ranked every one of them, 26 s, because
    # the guard read the quoted words as vocabulary misses. The phrase is
    # counted up to the threshold; past it the page is a sample, under it
    # the phrase ranks as before.
    def test_a_quoted_phrase_past_the_threshold_is_sampled
      seed_ubiquity_corpus
      searcher = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext)

      results = searcher.run('"aurora nox"', ubiquity_threshold: 2)
      assert_equal %w[urn:d:1:0 urn:d:1:1 urn:d:1:2 urn:d:1:3], results.map(&:urn), "the four holders, in corpus order"
      assert_equal Nabu::Query::Search::RANK_SKIP_NOTE, searcher.rank_note

      searcher.run('"aurora nox"', ubiquity_threshold: 4)
      assert_nil searcher.rank_note, "four holders under a threshold of four still rank"
    end

    # The P42-r3 regression pin (owner gate review): the pre-sample guard
    # served the HEAD of the posting list — twenty hits, all the first
    # matching document in id space, the same degenerate page for every
    # guarded term. The sampled page must draw across the corpus: with two
    # documents' postings and a page smaller than either, both documents
    # appear (seeded rng — the draw is deterministic under the seam).
    def test_guarded_page_samples_across_documents_not_the_first_document_head
      first = make_document(source: @open, urn: "urn:d:head", language: "lat")
      30.times { |i| make_passage(first, urn: "urn:d:head:#{i}", text: "aurora #{i}", sequence: i, language: "lat") }
      second = make_document(source: @open, urn: "urn:d:tail", language: "lat")
      30.times { |i| make_passage(second, urn: "urn:d:tail:#{i}", text: "aurora #{i}", sequence: i, language: "lat") }
      rebuild!
      searcher = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext, rng: ::Random.new(7))

      results = searcher.run("aurora", limit: 5, ubiquity_threshold: 2)
      assert_equal 5, results.size
      documents = results.map { |result| result.urn.rpartition(":").first }.uniq
      assert_operator documents.size, :>, 1,
                      "a sampled guarded page spans documents — the head-window page never did"
      insertion_order = results.map(&:urn).sort_by do |urn|
        [urn.start_with?("urn:d:head") ? 0 : 1, urn.split(":").last.to_i]
      end
      assert_equal insertion_order, results.map(&:urn),
                   "the sampled page presents in corpus (insertion) order"
    end

    # The snippet opens at the query's rarest word, every query word in it
    # marked: the earliest word in the line was the one marked, so a
    # common word took the snippet ("[of]") from the word sought.
    def test_the_snippet_opens_at_the_rarest_query_word_and_marks_every_one
      doc = make_document(source: @open, urn: "urn:e:1", language: "eng")
      4.times { |i| make_passage(doc, urn: "urn:e:1:#{i}", text: "the son of man #{i}", sequence: i, language: "eng") }
      make_passage(doc, urn: "urn:e:1:wrath", sequence: 9, language: "eng",
                        text: "of #{'and so the story goes ' * 6}the wrath of Achilles came")
      rebuild!

      snippet = search("of wrath").find { |result| result.urn == "urn:e:1:wrath" }.snippet
      assert_includes snippet, "⟪wrath⟫ ⟪of⟫ Achilles", "the rare word opens the window, both words marked"
      refute snippet.start_with?("⟪of⟫"), "the common word no longer takes the window"
    end

    # A guarded term under an index-side filter (--source, --lang): the
    # filtered postings sit in one narrow stretch of the index while the
    # draws used to spread over the whole of it, so nearly every draw
    # missed and the page came back with a handful of hits while --count
    # reported hundreds. The page must fill.
    def test_a_guarded_page_under_a_narrow_source_filter_fills
      narrow = make_document(source: @nc, urn: "urn:n:1", language: "lat")
      12.times { |i| make_passage(narrow, urn: "urn:n:1:#{i}", text: "aurora #{i}", sequence: i, language: "lat") }
      wide = make_document(source: @open, urn: "urn:w:1", language: "lat")
      600.times { |i| make_passage(wide, urn: "urn:w:1:#{i}", text: "aurora #{i}", sequence: i, language: "lat") }
      rebuild!
      searcher = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext, rng: ::Random.new(7))

      results = searcher.run("aurora", source: "nc", limit: 10, ubiquity_threshold: 2)
      assert_equal 10, results.size, "the page fills from the filtered postings"
      assert(results.all? { |result| result.urn.start_with?("urn:n:1:") })
      assert_equal 12, searcher.count("aurora", source: "nc")
    end

    def test_a_seeded_rng_makes_the_sampled_page_deterministic
      seed_ubiquity_corpus
      first = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext, rng: ::Random.new(11))
                                 .run("aurora", limit: 3, ubiquity_threshold: 2).map(&:urn)
      second = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext, rng: ::Random.new(11))
                                  .run("aurora", limit: 3, ubiquity_threshold: 2).map(&:urn)
      assert_equal first, second
    end

    def test_below_threshold_ranking_is_byte_identical_and_unannounced
      seed_ubiquity_corpus
      searcher = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext)

      results = searcher.run("aurora", ubiquity_threshold: 10)
      assert_equal "urn:d:1:dense", results.first.urn, "bm25 order exactly as before the guard"
      assert_nil searcher.rank_note, "no note when the rank was honestly computed"

      default = searcher.run("aurora")
      assert_equal "urn:d:1:dense", default.first.urn,
                   "the default threshold (~1M postings) never fires on a test-sized corpus"
      assert_nil searcher.rank_note
    end

    # The multi-term rule: the candidate set is rows matching the WHOLE query
    # (implicit AND), bounded by the RAREST term's df — a rare term ANDed with
    # a ubiquitous one keeps the candidate set small and ranking cheap, so the
    # guard must stay off even though one term alone would cross the threshold.
    def test_rare_term_anded_with_ubiquitous_term_keeps_the_ranked_path
      seed_ubiquity_corpus
      doc = make_document(source: @open, urn: "urn:d:2", language: "lat")
      make_passage(doc, urn: "urn:d:2:rara", text: "aurora rara", sequence: 0, language: "lat")
      rebuild!
      searcher = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext)

      results = searcher.run("aurora rara", ubiquity_threshold: 2)
      assert_equal %w[urn:d:2:rara], results.map(&:urn), "only one row carries both terms"
      assert_nil searcher.rank_note,
                 "df(aurora)=6 crosses the threshold alone, but min-df is df(rara)=1 — ranking is cheap"
    end

    # The timing guard at the REAL ceiling (the P96 assumption audit's
    # invariant): the threshold exists because the worst UNGUARDED ranked
    # page — a term just under UBIQUITY_THRESHOLD postings — must stay near
    # the ~1.5s live budget. A synthetic in-memory corpus at that df ranks
    # in ~30ms on this box, so the 1.5s bound is ~50x headroom: CI-safe
    # under load, but an order-of-magnitude regression in the ranked path
    # (a per-candidate join, a lost LIMIT) fails it. The companion term one
    # posting OVER the ceiling must take the guarded path, timed the same.
    RANK_BUDGET_SECONDS = 1.5

    def test_worst_unguarded_ranked_query_at_the_real_ceiling_stays_in_budget
      ceiling = Nabu::Query::Search::UBIQUITY_THRESHOLD
      doc = make_document(source: @open, urn: "urn:d:scale", language: "lat")
      rows = Array.new(ceiling + 1) do |i|
        text = i < ceiling - 1 ? "aurora lux verbum#{i % 997}" : "aurora verbum#{i % 997}"
        { document_id: doc.id, urn: "urn:d:scale:#{i}", sequence: i, language: "lat", text: text,
          text_normalized: Nabu::Normalize.search_form(text, language: "lat"),
          content_sha_raw: "x", revision: 1, withdrawn: false }
      end
      @catalog[:passages].multi_insert(rows)
      rebuild!

      ranked = timed_search("lux") # df = ceiling - 1: the worst page still ranked
      assert_nil ranked.fetch(:note), "df just under the ceiling must rank honestly"
      assert_equal 20, ranked.fetch(:hits)
      assert_operator ranked.fetch(:seconds), :<, RANK_BUDGET_SECONDS,
                      "worst unguarded ranked page blew the budget — re-measure the live curve"

      guarded = timed_search("aurora") # df = ceiling + 1: the guard must engage
      assert_equal Nabu::Query::Search::RANK_SKIP_NOTE, guarded.fetch(:note)
      assert_operator guarded.fetch(:seconds), :<, RANK_BUDGET_SECONDS
    end

    def timed_search(query)
      searcher = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext)
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      hits = searcher.run(query).size
      { seconds: Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, note: searcher.rank_note, hits: hits }
    end

    # The urn probe (the health golden replay) is ranking-independent by
    # design — the guard never rewrites it.
    def test_urn_probe_is_exempt_from_the_guard
      seed_ubiquity_corpus
      searcher = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext)

      results = searcher.run("aurora", urn: "urn:d:1:dense", ubiquity_threshold: 2)
      assert_equal %w[urn:d:1:dense], results.map(&:urn)
      assert_nil searcher.rank_note, "the urn probe serves one known row — nothing to guard"
    end

    def test_guard_composes_with_the_lang_filter
      seed_ubiquity_corpus
      grc = make_document(source: @open, urn: "urn:d:grc", language: "grc")
      make_passage(grc, urn: "urn:d:grc:1", text: "aurora", sequence: 0, language: "grc")
      rebuild!
      searcher = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext)

      results = searcher.run("aurora", lang: "grc", ubiquity_threshold: 2)
      assert_equal %w[urn:d:grc:1], results.map(&:urn),
                   "the corpus-order path applies the same filters (lang in-MATCH since P42-3)"
      assert_equal Nabu::Query::Search::RANK_SKIP_NOTE, searcher.rank_note
    end

    # Feature-detect fallback: when the vocabulary probe is unavailable
    # (pre-index db, an engine quirk — TermFrequency returns nil), the guard
    # is skipped and behavior is exactly today's, even above the threshold.
    def test_unavailable_probe_fails_open_to_the_ranked_path
      seed_ubiquity_corpus
      no_probe = Object.new
      def no_probe.candidate_ceiling(_variants, **) = nil
      searcher = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext, term_frequency: no_probe)

      results = searcher.run("aurora", ubiquity_threshold: 2)
      assert_equal "urn:d:1:dense", results.first.urn, "no probe → ranked, exactly as before P42-2"
      assert_nil searcher.rank_note
    end

    # --exact/--word run the verified-candidate path, not the plain ranked
    # page; the guard is scoped to the plain path only.
    def test_exact_path_is_outside_the_guard
      seed_ubiquity_corpus
      searcher = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext)

      results = searcher.run("aurora", exact: true, ubiquity_threshold: 2)
      refute_empty results
      assert_nil searcher.rank_note
    end

    # -- index-side --lang (P42-3) --------------------------------------------
    # The P40-r2 starvation genus, fixed at the index: passages_fts now
    # carries a language sentinel token, so plain-search --lang rides INSIDE
    # the MATCH and the inner window can no longer fill with wrong-language
    # rows. Against a pre-rebuild index (no column) the catalog-side path
    # runs byte-identically, honesty hint included — pinned via the
    # downgrade helper below.

    # The pre-P42-3 passages_fts shape — what the owner's live fulltext file
    # holds until the next full rebuild.
    OLD_FTS_DDL = <<~SQL
      CREATE VIRTUAL TABLE passages_fts USING fts5(
        text_normalized,
        urn UNINDEXED,
        passage_id UNINDEXED,
        tokenize = 'unicode61 remove_diacritics 2'
      )
    SQL

    # Rebuild passages_fts in its pre-P42-3 shape from the CATALOG — the
    # fresh index is contentless (P93-1), so nothing can be read back from
    # it — preserving passage-id (corpus) order.
    def downgrade_index!
      rows = @catalog[:passages]
             .join(:documents, id: Sequel[:passages][:document_id])
             .where(Sequel[:passages][:withdrawn] => false, Sequel[:documents][:withdrawn] => false)
             .order(Sequel[:passages][:id])
             .select_map([Sequel[:passages][:text_normalized], Sequel[:passages][:urn],
                          Sequel[:passages][:id]])
             .map { |text, urn, id| { text_normalized: text, urn: urn, passage_id: id } }
      @fulltext.drop_table(:passages_fts)
      @fulltext.run(OLD_FTS_DDL)
      @fulltext[:passages_fts].multi_insert(rows)
    end

    def test_lang_no_longer_starves_the_window_on_the_new_index
      seed_window_exhausting_corpus
      searcher = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext)

      results = searcher.run("arma", lang: "grc", limit: 1)
      assert_equal %w[urn:d:grc:1], results.map(&:urn),
                   "the in-MATCH lang filter reaches past the homograph wall (the P34/P40-r2 repro, fixed)"
      assert_nil searcher.incomplete_hint,
                 "lang rides in the MATCH — it cannot starve the window, so it no longer arms the hint"
    end

    # bm25 reads the document count of every phrase of its MATCH, the
    # language and source tokens among them: under --lang lat the Latin
    # token's millions of rows cost 0.7 s of a 0.8 s rank of 669 holders of
    # "et in terra pax hominibus" on the live index. A match set known to
    # be small is read with the filter as ids, then ranked by the query's
    # own words over those ids only.
    def test_a_small_filtered_match_set_is_ranked_by_its_words_alone
      seed_window_exhausting_corpus
      searcher = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext)
      ranked = []
      @fulltext.loggers << Logger.new(StringIO.new).tap do |logger|
        logger.formatter = proc { |_, _, _, message| ranked << message if message.include?("bm25") }
      end

      assert_equal %w[urn:d:grc:1], searcher.run("arma", lang: "grc", limit: 1).map(&:urn)
      refute_empty ranked
      assert(ranked.none? { |sql| sql.include?("language :") }, "the rank reads no language token")
      assert(ranked.all? { |sql| sql.include?("+rowid IN") }, "over the filtered ids")

      # the precedence rule's reach asks for the same ids: not read again
      reads = []
      @fulltext.loggers << Logger.new(StringIO.new).tap do |logger|
        logger.formatter = proc { |_, _, _, message| reads << message if message.include?("MATCH") }
      end
      assert_equal 1, searcher.phrase_match_ids(cap: 10).size
      assert_empty reads
    end

    def test_pre_rebuild_index_keeps_the_catalog_side_lang_path_byte_identical
      seed_window_exhausting_corpus
      downgrade_index!
      searcher = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext)

      results = searcher.run("arma", lang: "grc", limit: 1)
      assert_equal %w[urn:d:grc:1], results.map(&:urn),
                   "the pre-P42-3 window starves (the historical P34 pin) and the filtered walk completes it"
      assert_nil searcher.incomplete_hint
      page = searcher.run("arma", lang: "lat", limit: 1)
      assert_equal %w[lat], page.map(&:language), "a filling lang filter serves the same page as today"
      assert_nil searcher.incomplete_hint
    end

    def test_lang_filter_matches_the_typed_modern_code_index_side
      doc = make_document(source: @open, urn: "urn:d:is", language: "is")
      make_passage(doc, urn: "urn:d:is:1", text: "láta hann fara", sequence: 0, language: "is")
      rebuild!

      assert_equal %w[urn:d:is:1], search("láta", lang: "is").map(&:urn),
                   "P40-r2 honored in the MATCH too: the typed code is a member of its own equivalence set"

      downgrade_index!
      assert_equal %w[urn:d:is:1], search("láta", lang: "is").map(&:urn),
                   "the catalog-side fallback answers identically"
    end

    # The guard-composition pin: the language sentinel tokens live in the
    # fts vocabulary, but a plain query term that HAPPENS to be a language
    # code ("is" — English verb, Icelandic code) neither matches them nor
    # inherits their document frequency in the ubiquity probe.
    def test_language_tokens_neither_match_nor_trip_the_guard_for_code_shaped_words
      eng = make_document(source: @open, urn: "urn:d:eng", language: "eng")
      make_passage(eng, urn: "urn:d:eng:1", text: "this is the way", sequence: 0, language: "eng")
      ice = make_document(source: @open, urn: "urn:d:is", language: "is")
      5.times do |i|
        make_passage(ice, urn: "urn:d:is:#{i}", text: "aurora #{i}", sequence: i, language: "is")
      end
      rebuild!
      searcher = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext)

      results = searcher.run("is", ubiquity_threshold: 3)
      assert_equal %w[urn:d:eng:1], results.map(&:urn),
                   "the Icelandic rows' language tokens are sentinel-prefixed — a plain 'is' cannot match them"
      assert_nil searcher.rank_note,
                 "df('is') counts the ONE text occurrence, not the 5 language tokens — the guard stays off"
    end

    # -- index-side --source/--axis (P81-3) ----------------------------------
    # The same starvation genus as P42-3's --lang, found live 2026-08-20:
    # `search 王 --source sillok` returned empty because --source was a
    # catalog-side post-filter over the bounded global window, which held no
    # sillok row. passages_fts now carries a source sentinel token, so
    # --source (one slug) and --axis (its member slugs, already compiled to
    # a slug list CLI-side) ride INSIDE the MATCH. Against a pre-rebuild
    # index (no column) the catalog-side path runs byte-identically, honesty
    # hint included.

    def test_source_no_longer_starves_the_window_on_the_new_index
      seed_window_exhausting_corpus
      searcher = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext)

      results = searcher.run("arma", source: "nc", limit: 1)
      assert_equal %w[urn:d:grc:1], results.map(&:urn),
                   "the in-MATCH source filter reaches past the window the scoped source never entered"
      assert_nil searcher.incomplete_hint,
                 "source rides in the MATCH — it cannot starve the window, so it no longer arms the hint"
    end

    def test_axis_slugs_no_longer_starve_the_window_on_the_new_index
      seed_window_exhausting_corpus
      searcher = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext)

      results = searcher.run("arma", sources: ["nc"], limit: 1)
      assert_equal %w[urn:d:grc:1], results.map(&:urn),
                   "--axis compiles to its member slugs — the same in-MATCH lane as --source"
      assert_nil searcher.incomplete_hint
    end

    def test_lang_and_source_compose_inside_the_match
      seed_window_exhausting_corpus
      searcher = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext)

      results = searcher.run("arma", lang: "grc", source: "nc", limit: 1)
      assert_equal %w[urn:d:grc:1], results.map(&:urn), "both conjuncts filter the draw itself"
      assert_nil searcher.incomplete_hint

      mismatched = searcher.run("arma", lang: "lat", source: "nc", limit: 1)
      assert_empty mismatched, "no nc row is Latin — an honest empty"
      assert_nil searcher.incomplete_hint, "…and honestly empty: the MATCH itself proved exhaustion"
    end

    def test_empty_sources_list_is_no_filter_index_side_too
      seed_window_exhausting_corpus

      results = search("arma", sources: [], limit: 1)
      assert_equal 1, results.size, "an empty axis expansion never becomes a silent match-nothing filter"
    end

    def test_pre_rebuild_index_keeps_the_catalog_side_source_path_byte_identical
      seed_window_exhausting_corpus
      downgrade_index!
      searcher = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext)

      results = searcher.run("arma", source: "nc", limit: 1)
      assert_equal %w[urn:d:grc:1], results.map(&:urn),
                   "the pre-P81-3 window starves (the 2026-08-20 live defect) and the filtered walk completes it"
      assert_nil searcher.incomplete_hint
    end

    def test_guard_composes_with_the_source_filter
      seed_ubiquity_corpus
      nc_doc = make_document(source: @nc, urn: "urn:d:nc", language: "lat")
      make_passage(nc_doc, urn: "urn:d:nc:1", text: "aurora", sequence: 0, language: "lat")
      rebuild!
      searcher = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext)

      results = searcher.run("aurora", source: "nc", ubiquity_threshold: 2)
      assert_equal %w[urn:d:nc:1], results.map(&:urn),
                   "the sampled corpus-order path applies the in-MATCH source filter to the draw itself"
      assert_equal Nabu::Query::Search::RANK_SKIP_NOTE, searcher.rank_note
      refute_includes searcher.rank_note.to_s, "thinned",
                      "an in-MATCH source cannot thin the sampled page, so it never blames the sample"
    end

    def test_scan_mode_composes_the_source_filter_into_the_match
      seed_window_exhausting_corpus
      searcher = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext)

      results = searcher.run_scan("arma", source: "nc", limit: 1)
      assert_equal %w[urn:d:grc:1], results.map(&:urn),
                   "--scan walks only the scoped source's postings on the new index"
    end

    # -- the CJK bigram lane (P93-3) --------------------------------
    # A pure-CJK query rides the contentless bigram lane over the
    # cjk-flagged sources, so a substring INSIDE an unbroken Han run —
    # which unicode61's one-token-per-run treatment can never match —
    # finally answers. Out-of-scope sources keep their whole-run main-lane
    # matches; mixed/Latin queries never engage the lane.

    def cjk_seed!(slugs: %w[open])
      doc = make_document(source: @open, urn: "urn:d:han", language: "lzh")
      make_passage(doc, urn: "urn:d:han:1", text: "時乘六龍以御天", sequence: 0, language: "lzh")
      make_passage(doc, urn: "urn:d:han:2", text: "飛天之外別有天", sequence: 1, language: "lzh")
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext, cjk_slugs: slugs)
    end

    def test_cjk_substring_inside_a_run_now_matches
      cjk_seed!

      assert_equal %w[urn:d:han:1], search("六龍").map(&:urn),
                   "the mid-run case: 六龍 sits mid-run and must match through the bigram lane"
      assert_equal %w[urn:d:han:1], search("乘六龍以").map(&:urn),
                   "longer substrings phrase across consecutive bigrams"
    end

    def test_cjk_substring_answers_the_walk_and_the_count_through_the_lane
      cjk_seed!
      searcher = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext)

      assert_equal %w[urn:d:han:1], searcher.run_scan("六龍", lang: "lzh").map(&:urn),
                   "--scan walks the bigram lane too — a mid-run substring is no false empty"
      assert_equal 1, searcher.count("六龍"), "the count sees the lane's substring match"
      assert_equal 0, searcher.count("六龍", license: "nc"), "…through the catalog filters"
    end

    def test_cjk_snippet_brackets_the_substring_in_stored_text
      cjk_seed!

      hit = search("六龍").first
      assert_includes hit.snippet, "⟪六龍⟫",
                      "StoredSnippet locates the substring in the pristine text as usual"
    end

    def test_cjk_lane_composes_with_the_lang_filter
      cjk_seed!
      jpn_doc = make_document(source: @open, urn: "urn:d:jp", language: "jpn")
      make_passage(jpn_doc, urn: "urn:d:jp:1", text: "六龍の話", sequence: 0, language: "jpn")
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext, cjk_slugs: %w[open])

      assert_equal %w[urn:d:jp:1], search("六龍", lang: "jpn").map(&:urn),
                   "the language sentinel filters inside the lane's MATCH"
    end

    def test_cjk_out_of_scope_source_still_answers_whole_run_matches
      cjk_seed!(slugs: []) # nothing flagged — the lane is empty
      whole = make_document(source: @nc, urn: "urn:d:whole", language: "lzh")
      make_passage(whole, urn: "urn:d:whole:1", text: "六龍", sequence: 0, language: "lzh")
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext, cjk_slugs: [])

      assert_equal %w[urn:d:whole:1], search("六龍").map(&:urn),
                   "an un-flagged corpus keeps its whole-run main-lane matches — never fewer hits than before"
    end

    def test_cjk_scoped_and_main_lane_hits_merge_without_duplicates
      cjk_seed!
      whole = make_document(source: @nc, urn: "urn:d:whole", language: "lzh")
      make_passage(whole, urn: "urn:d:whole:1", text: "六龍", sequence: 0, language: "lzh")
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext, cjk_slugs: %w[open])

      urns = search("六龍").map(&:urn)
      assert_equal %w[urn:d:han:1 urn:d:whole:1], urns.sort,
                   "scoped substring hits and out-of-scope whole-run hits both serve, deduped"
    end

    def test_mixed_query_never_engages_the_cjk_lane
      cjk_seed!
      eng = make_document(source: @open, urn: "urn:d:eng", language: "eng")
      make_passage(eng, urn: "urn:d:eng:1", text: "the 六龍 dragons", sequence: 0, language: "eng")
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext, cjk_slugs: %w[open])

      assert_equal %w[urn:d:eng:1], search("六龍 dragons").map(&:urn),
                   "a mixed query keeps plain main-lane semantics"
    end

    def test_cjk_lane_degrades_when_the_tables_are_absent
      cjk_seed!
      @fulltext.drop_table(Nabu::Store::Indexer::CJK_TABLE)
      @fulltext.drop_table(Nabu::Store::Indexer::CJK_SCOPE_TABLE)

      assert_equal [], search("六龍").map(&:urn),
                   "a pre-P93 fulltext file serves main-lane semantics without erroring"
    end

    # -- the attic search (P93-2, owner ruling half 1) ------------------------------
    # --withdrawn scans the withdrawn set — passages themselves withdrawn
    # (revision-pruned) or under a swept document — as an on-request attic
    # inspection: substring match over the folded text, every hit labeled
    # with its reason. Default search never sees these rows (the two-level
    # visibility rule, unchanged).

    def test_withdrawn_search_scans_the_attic_with_reason_labels
      live = make_document(source: @open, urn: "urn:d:live")
      make_passage(live, urn: "urn:d:live:1", text: "μῆνιν ἄειδε θεά", sequence: 0)
      swept = make_document(source: @open, urn: "urn:d:swept", withdrawn: true)
      swept.update(withdrawn_reason: "upstream-gone", withdrawn_at: Time.utc(2026, 9, 1))
      make_passage(swept, urn: "urn:d:swept:1", text: "μῆνιν οὐλομένην", sequence: 0)
      pruned_doc = make_document(source: @open, urn: "urn:d:pruned")
      make_passage(pruned_doc, urn: "urn:d:pruned:1", text: "μῆνιν παλαιά", sequence: 0,
                               withdrawn: true)
      rebuild!
      searcher = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext)

      hits = searcher.run_withdrawn("μῆνιν")
      assert_equal %w[urn:d:pruned:1 urn:d:swept:1], hits.map(&:urn).sort
      swept_hit = hits.find { |hit| hit.urn == "urn:d:swept:1" }
      assert_equal "upstream-gone", swept_hit.reason
      refute_nil swept_hit.withdrawn_at
      assert_includes swept_hit.snippet, "⟪μῆνιν⟫", "the stored-text snippet brackets as usual"
      pruned_hit = hits.find { |hit| hit.urn == "urn:d:pruned:1" }
      assert_equal "revision-pruned", pruned_hit.reason,
                   "a passage-grain withdrawal is definitionally revision pruning"

      assert_equal %w[urn:d:live:1], search("μῆνιν").map(&:urn),
                   "default search never serves the attic"
    end

    def test_withdrawn_search_matches_substrings_and_reports_unrecorded_reasons
      legacy = make_document(source: @open, urn: "urn:d:legacy", withdrawn: true)
      make_passage(legacy, urn: "urn:d:legacy:1", text: "στρατηγοῦ λόγος", sequence: 0)
      rebuild!
      searcher = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext)

      hits = searcher.run_withdrawn("ρατηγ")
      assert_equal %w[urn:d:legacy:1], hits.map(&:urn),
                   "attic matching is substring over the folded text — the fragment idiom"
      assert_nil hits.first.reason, "a pre-P93 withdrawal has no recorded reason — honest nil"

      assert_empty searcher.run_withdrawn("οὐδαμοῦ"), "no match, empty page"
    end

    # -- term-less filtered browse (P42-6) -----------------------------------
    # The mode the shipped recipes always promised: no query, a content filter
    # narrows WHICH passages, and the catalog is listed in corpus order with no
    # ranking. The library method lists whatever the filters select (the
    # legality rule is a CLI seam, exercised in cli_test).

    def browse(**)
      Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext).browse(**)
    end

    def test_browse_returns_the_filtered_page_in_corpus_insertion_order
      # Insert z, then a, then m — corpus order is passage-id (insertion) order,
      # NOT urn/alphabetical and NOT rank (a browse does not rank).
      dated("urn:z", "zeta", 100, 100)
      dated("urn:a", "alpha", 100, 100)
      dated("urn:m", "mu", 100, 100)
      rebuild!
      assert_equal %w[urn:z:1 urn:a:1 urn:m:1], browse(from: 1, to: 200).map(&:urn),
                   "corpus order is insertion (passage id) order, consistent with the ubiquity guard"
    end

    def test_browse_honors_the_limit
      5.times { |i| dated("urn:d#{i}", "text#{i}", 100, 100) }
      rebuild!
      assert_equal 2, browse(from: 1, to: 200, limit: 2).size, "--limit caps a browse page exactly"
    end

    def test_browse_never_arms_the_incomplete_hint_even_on_a_short_page
      # One dated doc, a generous limit: the page comes back SHORT under an
      # active content filter — the exact shape that arms the ranked-search
      # honesty hint. A browse has no inner window, so the hint must NOT arm.
      dated("urn:a", "alpha", 100, 100)
      rebuild!
      searcher = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext)
      page = searcher.browse(from: 1, to: 200, limit: 20)
      assert_equal 1, page.size, "one match, well under the limit"
      assert_nil searcher.incomplete_hint, "page-fill is exact for a browse — no incomplete-page hint"
      assert_nil searcher.rank_note, "a browse does not rank — no rank-skip note"
    end

    def test_browse_snippet_is_a_leading_stored_window_with_no_brackets
      dated("urn:a", "μῆνιν ἄειδε θεά", 100, 100)
      rebuild!
      hit = browse(from: 1, to: 200).first
      assert_equal "μῆνιν ἄειδε θεά", hit.snippet,
                   "no term to bracket — the pristine STORED text (accents intact), not the folded form"
      refute_includes hit.snippet, "[", "a browse snippet carries no highlight"
    end

    def test_browse_lists_by_genre_facet_alone
      faceted("urn:e:1", "dis manibus", { "genre" => %w[epitaph titsep] })
      faceted("urn:e:2", "dis manibus", { "genre" => ["votive inscription", "titsac"] })
      rebuild!
      assert_equal %w[urn:e:1:1], browse(facets: { "genre" => "epitaph" }).map(&:urn),
                   "a genre facet is a content filter — legal and selective, term-less"
    end

    def test_browse_lists_by_loans_facet_alone
      loaned("urn:c:1", "ⲡⲛⲟⲩⲧⲉ ⲁⲅⲁⲑⲟⲥ", { "grc" => 2 })
      loaned("urn:c:2", "ⲡⲛⲟⲩⲧⲉ", { "hbo" => 1 })
      rebuild!
      assert_equal %w[urn:c:1:1], browse(loans: "grc").map(&:urn),
                   "the loans facet alone narrows content — a legal term-less browse"
    end

    # -- the loans posting (Store::LoanIndex) serves the browse once built --

    def post_loans!
      Nabu::Store::LoanIndex.rebuild!(catalog: @catalog, sources: %w[open])
    end

    def test_a_built_loans_posting_serves_the_browse_off_the_table
      first = loaned("urn:c:1", "ⲡⲛⲟⲩⲧⲉ ⲁⲅⲁⲑⲟⲥ", { "grc" => 2 })
      loaned("urn:c:2", "ⲡⲛⲟⲩⲧⲉ", { "hbo" => 1 })
      loaned("urn:c:3", "ⲡⲉ", { "GRC" => 1 })
      rebuild!
      post_loans!
      assert_equal %w[urn:c:1:1 urn:c:3:1], browse(loans: "grc").map(&:urn), "corpus order, case-insensitive"

      # The posting, not the annotations, answers: a passage whose stored
      # annotations lost the layer since the projection still reads as
      # posted until the next refresh — the discriminating probe.
      Nabu::Store::Passage.where(document_id: first.id).update(annotations_json: "{}")
      assert_equal %w[urn:c:1:1 urn:c:3:1], browse(loans: "grc").map(&:urn)
      assert_equal %w[urn:c:1:1 urn:c:3:1], browse(loans: "grc", source: "open").map(&:urn),
                   "a shelf the posting covers reads the posting too"
    end

    def test_the_posting_browse_composes_with_the_other_filters_and_the_limit
      loaned("urn:c:1", "ⲡⲛⲟⲩⲧⲉ", { "grc" => 1 }, language: "eng")
      loaned("urn:c:2", "ⲡⲛⲟⲩⲧⲉ", { "grc" => 1 })
      loaned("urn:c:3", "ⲡⲉ", { "grc" => 1 })
      rebuild!
      post_loans!
      assert_equal %w[urn:c:2:1 urn:c:3:1], browse(loans: "grc", lang: "cop").map(&:urn)
      assert_equal %w[urn:c:1:1], browse(loans: "grc", limit: 1).map(&:urn)
      assert_empty browse(loans: "grc", source: "nc"), "an uncovered shelf keeps the in-place read"
      assert_empty browse(loans: "xyz")
    end

    def test_the_posting_walk_reads_slice_after_slice_until_the_page_fills
      urns = Array.new(5) { |i| loaned("urn:c:#{i}", "ⲡⲉ", { "grc" => 1 }, language: i.even? ? "eng" : "cop") }
                  .map { |doc| "#{doc.urn}:1" }
      rebuild!
      post_loans!
      searcher = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext)
      dataset = @catalog[:passages].where(language: "cop").order(Sequel[:passages][:id])
                                   .select(Sequel[:passages][:urn])
      page = searcher.loan_posting_page(dataset, "grc", 2, slice: 2)
      assert_equal [urns[1], urns[3]], page.map { |row| row[:urn] }, "thinned slices walk on"
      assert_equal [urns[1], urns[3]], searcher.loan_posting_page(dataset, "grc", 9, slice: 2).map { |row| row[:urn] },
                   "the walk stops at the posting's end"
    end

    # Composition with the shelf-selectors (--lang/--license/--axis) WHEN a
    # content filter is present — the legal combined form.
    def dated_in(urn, language:, source:, year: 100)
      doc = make_document(source: source, urn: urn, language: language)
      make_passage(doc, urn: "#{urn}:1", text: "verbum", sequence: 1, language: language)
      @catalog[:document_axes].insert(document_id: doc.id, not_before: year, not_after: year,
                                      precision: "x", axis_source: "x")
    end

    def test_browse_composes_with_lang_under_a_content_filter
      dated_in("urn:g", language: "grc", source: @open)
      dated_in("urn:l", language: "lat", source: @open)
      rebuild!
      assert_equal %w[urn:g:1], browse(from: 1, to: 200, lang: "grc").map(&:urn),
                   "--lang scopes the browse the date filter made legal"
    end

    def test_browse_composes_with_license_under_a_content_filter
      dated_in("urn:o", language: "grc", source: @open) # open
      dated_in("urn:n", language: "grc", source: @nc)   # nc
      rebuild!
      assert_equal %w[urn:o:1], browse(from: 1, to: 200, license: "open").map(&:urn)
    end

    def test_browse_composes_with_a_source_membership_axis_under_a_content_filter
      dated_in("urn:o", language: "grc", source: @open)
      dated_in("urn:n", language: "grc", source: @nc)
      rebuild!
      assert_equal %w[urn:o:1], browse(from: 1, to: 200, sources: ["open"]).map(&:urn),
                   "the --axis membership list scopes the browse, the date filter making it legal"
    end

    # -- the meter facet (P45-5): search --meter over the P44-6/7 enrichments --

    def meter_doc!(scanned_text: "arma uirumque cano", plain_text: "arma alia linea",
                   meter: "H", pattern: "DSDS", model: "pedecerto")
      doc = make_document(source: @open, urn: "urn:m:1", language: "lat")
      make_passage(doc, urn: "urn:m:1:1", text: scanned_text, sequence: 0, language: "lat")
      make_passage(doc, urn: "urn:m:1:2", text: plain_text, sequence: 1, language: "lat")
      add_meter!("urn:m:1:1", meter: meter, pattern: pattern, model: model)
    end

    def add_meter!(urn, meter:, pattern: "DSDS", model: "pedecerto")
      Nabu::Store::Enrichment.write!(
        @catalog, passage_id: @catalog[:passages].where(urn: urn).get(:id),
                  kind: "meter", model: model, model_version: "test",
                  payload: { "meter" => meter, "pattern" => pattern }
      )
    end

    def searcher
      @searcher ||= Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext)
    end

    def test_meter_filter_restricts_hits_to_scanned_passages_and_names_its_source
      meter_doc!
      rebuild!
      results = searcher.run("arma", meter: "H")
      assert_equal %w[urn:m:1:1], results.map(&:urn),
                   "only the passage carrying a matching meter enrichment survives the filter"
      assert_equal "meter: pedecerto enrichments", searcher.meter_note,
                   "an active meter filter names its source layer"
      searcher.run("arma")
      assert_nil searcher.meter_note, "no meter filter, no note — reset per run"
    end

    def test_meter_filter_is_case_insensitive_and_composes_with_pattern
      meter_doc!
      rebuild!
      assert_equal %w[urn:m:1:1], searcher.run("arma", meter: "h").map(&:urn),
                   "meter codes match case-insensitively (pedecerto H, hypotactic lowercase names)"
      assert_equal %w[urn:m:1:1], searcher.run("arma", meter: "H", meter_pattern: "dsds").map(&:urn)
      assert_empty searcher.run("arma", meter: "H", meter_pattern: "SSSS"),
                   "a non-matching foot pattern excludes the hit"
      assert_equal %w[urn:m:1:1], searcher.run("arma", meter_pattern: "DSDS").map(&:urn),
                   "the pattern filter stands alone too"
    end

    def test_meter_filter_with_no_meter_data_explains_itself
      doc = make_document(source: @open, urn: "urn:m:1", language: "lat")
      make_passage(doc, urn: "urn:m:1:1", text: "arma uirumque cano", sequence: 0, language: "lat")
      rebuild!
      assert_empty searcher.run("arma", meter: "H")
      assert_match(/no meter enrichments/, searcher.meter_note,
                   "an empty meter layer explains itself — never a silent zero")
      assert_match(/pedecerto|hypotactic/, searcher.meter_note, "the note names the producing syncs")
    end

    def test_meter_filter_unknown_code_names_the_known_values
      meter_doc!
      add_meter!("urn:m:1:2", meter: "dactylic hexameter", pattern: "-uu", model: "hypotactic")
      rebuild!
      assert_empty searcher.run("arma", meter: "Q")
      assert_match(/'Q' matches no meter enrichment/, searcher.meter_note)
      assert_match(/known meters: .*H/, searcher.meter_note, "the miss lists what IS scannable")
      assert_match(/dactylic hexameter/, searcher.meter_note)
    end

    def test_meter_note_names_every_producer_present
      meter_doc!
      add_meter!("urn:m:1:2", meter: "H", pattern: "-uu", model: "hypotactic")
      rebuild!
      searcher.run("arma", meter: "H")
      assert_equal "meter: hypotactic/pedecerto enrichments", searcher.meter_note,
                   "both live producers named, stable order"
    end

    def test_browse_lists_by_meter_filter_alone
      meter_doc!
      rebuild!
      assert_equal %w[urn:m:1:1], searcher.browse(meter: "H").map(&:urn),
                   "the meter facet narrows content — a legal term-less browse"
      assert_equal "meter: pedecerto enrichments", searcher.meter_note
    end

    def test_meter_filter_counts_as_an_active_filter_for_page_honesty
      meter_doc!
      rebuild!
      # The scanned passage exists but the query only matches the unscanned
      # one — the filtered page is empty, honestly, with the source note.
      assert_empty searcher.run("alia", meter: "H")
      assert_equal "meter: pedecerto enrichments", searcher.meter_note
    end

    # -- --words: the Tibetan word-grain post-filter (P54-4) ------------------
    # Tibetan is indexed at SYLLABLE grain (the xct EWTS fold spaces each
    # tsheg), so a multi-syllable query also lands on an ACCIDENTAL syllable
    # run crossing a word boundary. words: true post-filters the page against
    # the nabu-data xct/segmentation vocabulary (Nabu::TibetanWords): a hit
    # survives only if SOME occurrence of the query in the stored text runs
    # word boundary to word boundary.

    def tibetan_words_seam
      @tibetan_words_seam ||= Nabu::TibetanWords.load(Nabu::TestSupport.fixtures("nabu-data"))
    end

    # A seam that must never be consulted — pins the paths that promise not
    # to segment anything.
    def poison_seam
      seam = Object.new
      def seam.segment(_text) = raise "the word-grain seam must not be touched on this path"
      seam
    end

    def words_searcher(seam)
      Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext, tibetan_words: seam)
    end

    # The discriminating pair, built from fixture-vocabulary tokens (the
    # published Forms རབ་སྟོན, གསུང་རབ and སྟོན་པ): the SAME syllable sequence
    # རབ་སྟོན stands once as a true word and once as an accidental run across
    # the གསུང་རབ | སྟོན་པ word boundary.
    def seed_word_grain_pair
      doc = make_document(source: @open, urn: "urn:d:xct", title: "Buston", language: "xct")
      make_passage(doc, urn: "urn:d:xct:word", text: "རབ་སྟོན།", sequence: 0, language: "xct")
      make_passage(doc, urn: "urn:d:xct:run", text: "གསུང་རབ་སྟོན་པ།", sequence: 1, language: "xct")
      rebuild!
    end

    def test_words_keeps_the_word_aligned_hit_and_drops_the_accidental_run
      seed_word_grain_pair
      # The construction, proven by the seam itself (self-documenting): the
      # query IS a word in one passage and crosses a word boundary in the
      # other.
      assert_equal %w[རབ་སྟོན །], tibetan_words_seam.segment("རབ་སྟོན།").map(&:form)
      assert_equal %w[གསུང་རབ་ སྟོན་པ །], tibetan_words_seam.segment("གསུང་རབ་སྟོན་པ།").map(&:form)

      searcher = words_searcher(tibetan_words_seam)
      assert_equal %w[urn:d:xct:run urn:d:xct:word], searcher.run("རབ་སྟོན").map(&:urn).sort,
                   "precondition: both passages are plain-search hits for the syllable sequence"

      hits = searcher.run("རབ་སྟོན", words: true)
      assert_equal %w[urn:d:xct:word], hits.map(&:urn),
                   "--words keeps the word-aligned hit and drops the accidental run"
      assert searcher.word_grain, "the applied filter announces itself (the payload marker)"
      assert_nil searcher.words_note, "no degrade note when the filter really ran"
    end

    # A query that omits the word's TRAILING TSHEG still aligns: the token
    # keeps its trailing tsheg (the vocabulary key strips it, the substring
    # form does not), so the located span ends just before it — the end check
    # skips a tsheg run to the boundary behind it.
    def test_words_accepts_a_match_ending_just_before_the_words_trailing_tsheg
      doc = make_document(source: @open, urn: "urn:d:xct", language: "xct")
      make_passage(doc, urn: "urn:d:xct:tsheg", text: "རབ་སྟོན་གསུང་རབ།", sequence: 0, language: "xct")
      rebuild!
      assert_equal %w[རབ་སྟོན་ གསུང་རབ །], tibetan_words_seam.segment("རབ་སྟོན་གསུང་རབ།").map(&:form),
                   "the leading word carries its trailing tsheg — the span end sits inside the token"

      hits = words_searcher(tibetan_words_seam).run("རབ་སྟོན", words: true)
      assert_equal %w[urn:d:xct:tsheg], hits.map(&:urn),
                   "a tsheg-final word is still a word-aligned match for the tsheg-less query"
    end

    # ANY aligned occurrence rescues the hit: this passage carries the
    # accidental run first AND the true word later.
    def test_words_keeps_a_hit_whose_second_occurrence_aligns
      doc = make_document(source: @open, urn: "urn:d:xct", language: "xct")
      make_passage(doc, urn: "urn:d:xct:both", text: "གསུང་རབ་སྟོན་པ་རབ་སྟོན།", sequence: 0, language: "xct")
      rebuild!
      assert_equal %w[གསུང་རབ་ སྟོན་པ་ རབ་སྟོན །],
                   tibetan_words_seam.segment("གསུང་རབ་སྟོན་པ་རབ་སྟོན།").map(&:form)

      hits = words_searcher(tibetan_words_seam).run("རབ་སྟོན", words: true)
      assert_equal %w[urn:d:xct:both], hits.map(&:urn),
                   "the first occurrence crosses a boundary, the second IS the word — the hit survives"
    end

    # The non-negotiable default pin: flag off is byte-identical to plain
    # search AND never touches the seam (a poisoned seam would raise).
    def test_words_off_is_byte_identical_and_never_touches_the_seam
      seed_word_grain_pair
      baseline = words_searcher(nil).run("རབ་སྟོན")
      poisoned = words_searcher(poison_seam)
      assert_equal baseline, poisoned.run("རབ་སྟོན"),
                   "flag off: value-identical Results, the seam never consulted"
      assert_nil poisoned.words_note
      assert_nil poisoned.word_grain
    end

    def test_words_without_the_module_degrades_to_plain_search_with_the_note
      seed_word_grain_pair
      searcher = words_searcher(nil) # load_default nil — nabu-data not synced
      hits = searcher.run("རབ་སྟོན", words: true)
      assert_equal 2, hits.size, "plain results — the filter degraded, never an error"
      assert_equal Nabu::Query::Search::WORDS_MODULE_NOTE, searcher.words_note
      assert_equal "word-grain: nabu-data module not synced — run: nabu sync nabu-data",
                   searcher.words_note
      assert_nil searcher.word_grain

      searcher.run("རབ་སྟོན")
      assert_nil searcher.words_note, "the note resets per run, like every other note"
    end

    def test_words_with_a_non_tibetan_query_degrades_with_the_script_note
      doc = make_document(source: @open, urn: "urn:d:1")
      make_passage(doc, urn: "urn:d:1:1", text: "μῆνιν ἄειδε θεά", sequence: 0)
      rebuild!
      searcher = words_searcher(poison_seam) # the script check comes FIRST: nothing segments
      hits = searcher.run("μηνιν", words: true)
      assert_equal %w[urn:d:1:1], hits.map(&:urn), "plain results ride through"
      assert_equal Nabu::Query::Search::WORDS_SCRIPT_NOTE, searcher.words_note
      assert_equal "word-grain: only for Tibetan-script queries", searcher.words_note
      assert_nil searcher.word_grain
    end

    # -- Buckwalter (quranic-corpus) ---------------------------------------------

    # The quranic-corpus search form is the Arabic its Buckwalter encodes
    # (QuranicCorpus.search_source), minted here exactly as the adapter
    # mints it, over the shelf's real stored Q 112:1 and 112:2.
    def seed_quranic_corpus
      qac = Nabu::Store::Source.create(slug: "quranic-corpus", name: "QAC", adapter_class: "TestAdapter",
                                       license_class: "research_private")
      doc = make_document(source: qac, urn: "urn:nabu:quranic-corpus:112", language: "ara-Latn")
      ["qulo huwa {ll~ahu >aHadN", "{ll~ahu {lS~amadu"].each_with_index do |text, index|
        Nabu::Store::Passage.create(
          document_id: doc.id, urn: "urn:nabu:quranic-corpus:112:#{index + 1}", sequence: index,
          language: "ara-Latn", text: text, content_sha_raw: "x", revision: 1,
          text_normalized: Nabu::Normalize.search_form(Nabu::Adapters::QuranicCorpus.search_source(text),
                                                       language: "ara-Latn")
        )
      end
      rebuild!
    end

    def test_an_arabic_script_query_reaches_the_buckwalter_shelf_unscoped
      seed_quranic_corpus
      assert_equal %w[urn:nabu:quranic-corpus:112:1], search("قُلْ هُوَ").map(&:urn)
      assert_equal %w[urn:nabu:quranic-corpus:112:2], search("الصمد").map(&:urn)
      hit = search("الصمد").first
      assert_equal "{ll~ahu {lS~amadu", hit.text, "the hit displays the stored Buckwalter"
      assert_equal "{ll~ahu {lS~amadu", hit.snippet, "known limit: the Latin snippet fold cannot bracket an Arabic hit"
    end

    def test_a_buckwalter_query_reaches_the_shelf_when_the_search_is_scoped_to_it
      seed_quranic_corpus
      assert_equal %w[urn:nabu:quranic-corpus:112:1], search("qulo huwa", source: "quranic-corpus").map(&:urn)
      assert_equal %w[urn:nabu:quranic-corpus:112:1], search("qulo", sources: %w[quranic-corpus]).map(&:urn)
      assert_equal %w[urn:nabu:quranic-corpus:112:1 urn:nabu:quranic-corpus:112:2],
                   search("{ll~ahu", lang: "ara-Latn").map(&:urn).sort,
                   "a whole Buckwalter word, braces and shadda included"
      assert_equal %w[urn:nabu:quranic-corpus:112:2], search("{lS~amadu", source: "quranic-corpus").map(&:urn)
      assert_empty search("{lsamadu", source: "quranic-corpus"), "s (س) is not the emphatic S (ص)"
    end

    def test_a_latin_query_is_never_read_as_buckwalter_unscoped
      seed_quranic_corpus
      doc = make_document(source: @open, urn: "urn:d:ara", language: "ara")
      make_passage(doc, urn: "urn:d:ara:1", text: "من الناس", sequence: 0, language: "ara")
      rebuild!
      assert_empty search("man"), "English 'man' must not become Arabic من library-wide"
      assert_empty search("qulo")
      assert_empty search("man", sources: %w[quranic-corpus open]),
                   "a source list (an axis) mixing in Arabic-script shelves is not a Buckwalter scope"
    end

    # -- the Polyglotta's Tibetan romanization -----------------------------------
    # Some Tibetan columns of the Bibliotheca Polyglotta are romanized with
    # ṅ ñ ś ź where Wylie writes ng ny sh zh (v1119-xct1:1, verbatim below);
    # the index folds the marks away, so a Wylie query reaches them through
    # the bare letters — when the search is confined to the source or to
    # Tibetan.

    def seed_polyglotta_tibetan
      source = Nabu::Store::Source.create(slug: "polyglotta-tlb", name: "TLB", adapter_class: "TestAdapter",
                                          license_class: "attribution")
      doc = make_document(source: source, urn: "urn:nabu:polyglotta-tlb:v1119-xct1", language: "xct-Latn")
      make_passage(doc, urn: "urn:nabu:polyglotta-tlb:v1119-xct1:1", sequence: 0, language: "xct-Latn",
                        text: "las gaṅ źe na | sems pa’i las daṅ | bsams pa’i las te | las kyi mtshan ñid " \
                              "mdor bsdus pa’o ||")
      latin = make_document(source: @open, urn: "urn:d:lat", language: "lat")
      make_passage(latin, urn: "urn:d:lat:1", text: "sine las gan ze na", sequence: 0, language: "lat")
      rebuild!
    end

    def test_a_wylie_query_reaches_the_polyglotta_romanization_in_its_scope
      seed_polyglotta_tibetan
      urn = "urn:nabu:polyglotta-tlb:v1119-xct1:1"
      assert_equal [urn], search("las gang zhe na", source: "polyglotta-tlb").map(&:urn)
      assert_equal [urn], search("mtshan nyid", source: "polyglotta-tlb").map(&:urn), "tsh stays tsh"
      assert_equal [urn], search("gang zhe", lang: "xct-Latn").map(&:urn)
      assert_empty search("shine"), "never unscoped: English sh is not ś"
      refute_includes search("las gang zhe na").map(&:urn), "urn:d:lat:1"
    end

    # -- filtered pages never answer a false "no matches" --------------------
    # The live failure: `search Venus --place Pompeii --from 1 --to 79`
    # printed "no matches" while --scan found the inscriptions at once —
    # the catalog-side filters thinned a bounded window (ranked, or the
    # guard's sample) of a common term to nothing. A short filtered page is
    # now completed by walking the term's matches in corpus order through
    # the same filters, so an empty page means the walk saw every match.

    # +undated+ short Latin rows (they outrank and outnumber everything),
    # then ONE long Pompeian row dated 50–60 CE — last in corpus order.
    def seed_common_term_with_a_rare_filtered_hit(undated: 30)
      lat = make_document(source: @open, urn: "urn:v:lat", language: "lat")
      undated.times do |i|
        make_passage(lat, urn: "urn:v:lat:#{i}", text: "venus #{i}", sequence: i, language: "lat")
      end
      pompeii = make_document(source: @open, urn: "urn:v:cil", language: "lat")
      make_passage(pompeii, urn: "urn:v:cil:1", sequence: 0, language: "lat",
                            text: "venus pompeiana sits far down the rank because this wall text is long")
      @catalog[:document_axes].insert(document_id: pompeii.id, not_before: 50, not_after: 60,
                                      precision: "x", place_name: "Pompeii", axis_source: "edr")
      rebuild!
    end

    def test_ranked_window_thinned_by_filters_is_completed_by_the_filtered_walk
      seed_common_term_with_a_rare_filtered_hit
      searcher = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext)
      searcher.whole_window_cap = 0

      results = searcher.run("venus", place: "Pompeii", from: 1, to: 79, limit: 1)
      assert_equal %w[urn:v:cil:1], results.map(&:urn),
                   "the filtered match beyond the ranked window is found without --scan"
      assert_nil searcher.incomplete_hint, "the walk saw every match — the page is complete"
      assert_match(/walk/, searcher.rank_note.to_s, "the completed page says how it was filled")
    end

    def test_sampled_page_thinned_by_filters_is_completed_by_the_filtered_walk
      seed_common_term_with_a_rare_filtered_hit
      searcher = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext, rng: ::Random.new(7))

      results = searcher.run("venus", place: "Pompeii", from: 1, to: 79, limit: 1, ubiquity_threshold: 2)
      assert_equal %w[urn:v:cil:1], results.map(&:urn),
                   "a term above the ubiquity threshold + a place filter returns the known hit"
      assert_nil searcher.incomplete_hint
      assert_match(/too common to rank/, searcher.rank_note)
    end

    def test_an_empty_filtered_page_after_a_whole_walk_is_the_truth
      seed_common_term_with_a_rare_filtered_hit
      searcher = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext)

      assert_empty searcher.run("venus", place: "Herculaneum", limit: 1)
      assert_nil searcher.incomplete_hint, "every match was walked — this 'no matches' is honest"
      assert_empty searcher.run("venus", place: "Herculaneum", limit: 1, ubiquity_threshold: 2)
      assert_nil searcher.incomplete_hint, "the sampled path walks too before it says nothing"
    end

    def test_a_bounded_walk_says_it_was_bounded_and_names_the_flag_that_walks_everything
      seed_common_term_with_a_rare_filtered_hit
      searcher = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext)
      searcher.whole_window_cap = 0

      results = searcher.run("venus", place: "Pompeii", limit: 1, walk_ceiling: 5)
      assert_empty results, "the ceiling fell before the Pompeian row"
      assert_match(/first 5 matches/, searcher.incomplete_hint, "the bound is named")
      assert_match(/--scan/, searcher.incomplete_hint, "and the flag that walks everything")
    end

    def test_count_totals_the_matches_under_the_filters
      seed_common_term_with_a_rare_filtered_hit
      searcher = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext)

      assert_equal 31, searcher.count("venus"), "no filter: the whole match set"
      assert_equal 1, searcher.count("venus", place: "Pompeii", from: 1, to: 79)
      assert_equal 0, searcher.count("venus", place: "Herculaneum")
      assert_equal 31, searcher.count("venus", lang: "lat"), "an index-side filter counts in the MATCH"
      assert_equal 0, searcher.count("venus", license: "nc")
      assert_equal 1, searcher.count("venus", place: "Pompeii", scan_page: 4),
                   "the counting walk pages through every match"
    end

    # -- the full-text match drives --lang, never the language index ----------
    # The live catalog's language-index statistics (334 rows per value)
    # make `language IN (…) AND id IN (…)` look cheaper by the language
    # index than by the primary key. Every catalog read of text search
    # probes ids the MATCH already chose, so the language conjunct must
    # never pick the plan; browse (no ids) keeps its plain conjunct.

    # The live catalog's own sqlite_stat1 rows for the three tables
    # (2026-12-23), the CatalogJoin::IdListProbes pin's figures.
    LIVE_CATALOG_STATS = [
      ["passages", "passages_language_index", "152627499 334"],
      ["passages", "passages_document_id_sequence_index", "152627499 1 1"],
      ["passages", "passages_urn_index", "152627499 1"], ["sources", "sources_slug_index", "572 1"],
      ["documents", "documents_language_index", "3707521 334"], ["documents", "documents_urn_index", "3707521 1"],
      ["documents", "documents_source_id_index", "3707521 501"]
    ].freeze

    def live_catalog_statistics!
      @catalog.run("ANALYZE")
      @catalog[:sqlite_stat1].where(tbl: %w[passages documents sources]).delete
      LIVE_CATALOG_STATS.each { |tbl, idx, stat| @catalog[:sqlite_stat1].insert(tbl: tbl, idx: idx, stat: stat) }
      @catalog.run("ANALYZE sqlite_schema")
    end

    # The SELECTs over passages +db+ runs inside the block.
    def statements_on(db)
      lines = []
      logger = Object.new
      logger.define_singleton_method(:info) { |msg| lines << msg }
      %i[debug warn error].each { |level| logger.define_singleton_method(level) { |_| nil } }
      db.loggers << logger
      yield
      lines.filter_map { |line| line[/SELECT .*/] }
    ensure
      db.loggers.delete(logger)
    end

    def plan_of(sql) = @catalog.fetch("EXPLAIN QUERY PLAN #{sql}").map { |row| row[:detail] }

    PLAIN_LANGUAGE = "`passages`.`language` IN"
    PROBED_LANGUAGE = "coalesce(`passages`.`language`, '') IN"

    def test_text_search_id_probes_never_plan_from_the_language_index
      seed_window_exhausting_corpus
      downgrade_index! # no language column: --lang stays catalog-side, on every id probe
      live_catalog_statistics!
      searcher = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext)
      reads = statements_on(@catalog) do
        assert_equal %w[urn:d:grc:1], searcher.run("arma", lang: "grc", limit: 1).map(&:urn)
        assert_equal 1, searcher.count("arma", lang: "grc")
        assert_equal 10, searcher.count("arma", lang: "lat")
        assert_equal %w[urn:d:grc:1], searcher.run_scan("arma", lang: "grc").map(&:urn)
        assert_equal %w[urn:d:grc:1], searcher.run("arma", lang: "grc", exact: true, limit: 1).map(&:urn)
      end
      probes = reads.select { |sql| sql.include?("FROM `passages`") && sql.include?("`passages`.`id` IN") }
      assert_operator probes.size, :>=, 5, "the window, walk, count, scan and exact reads are all seen"
      probes.each do |sql|
        assert_includes sql, PROBED_LANGUAGE, "every probe is the id probe, its language conjunct kept"
        refute(plan_of(sql).any? { |step| step.include?("passages_language_index") }, plan_of(sql).inspect)
      end

      # A fixture's probes are short; the live ones run to 10,000 ids
      # (SCAN_MODE_PAGE), where the plain conjunct takes the plan.
      ids = (1..5_000).to_a
      long = searcher.send(:id_probe, ids, lang: "grc", license: nil).select(Sequel[:passages][:id]).sql
      plain = long.sub(PROBED_LANGUAGE, PLAIN_LANGUAGE)
      assert(plan_of(plain).any? { |step| step.include?("passages_language_index") },
             "control: under these statistics the plain conjunct drives a long probe from the language index")
      refute(plan_of(long).any? { |step| step.include?("passages_language_index") }, plan_of(long).inspect)
      assert_match(/USING INTEGER PRIMARY KEY/, plan_of(long).first)
    end

    # Browse has no ids to probe: its language conjunct stays plain, so
    # its plans are untouched.
    def test_browse_keeps_the_plain_language_conjunct
      seed_window_exhausting_corpus
      searcher = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext)
      reads = statements_on(@catalog) { searcher.browse(lang: "lat", limit: 3) }
      browse = reads.find { |sql| sql.include?("FROM `passages`") }
      assert_includes browse, PLAIN_LANGUAGE
      refute_includes browse, PROBED_LANGUAGE
    end

    # --exact/--word under --lang: the language rides in the MATCH (kept
    # catalog-side, it let another language's candidates fill the scan),
    # and the rank reads the query's words alone over the language's ids
    # (a ranked MATCH carrying the language token read 1.0 s for λόγος
    # under grc against 0.2 s, measured 2026-12-23). Their page probes are
    # id probes, read by primary key, with no language conjunct left.
    def test_exact_and_word_pages_probe_by_primary_key_under_lang
      seed_window_exhausting_corpus
      live_catalog_statistics!
      searcher = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext)
      reads = nil
      index_reads = statements_on(@fulltext) do
        reads = statements_on(@catalog) do
          assert_equal %w[urn:d:grc:1], searcher.run("arma", lang: "grc", exact: true, limit: 1).map(&:urn)
          assert_equal %w[urn:d:grc:1], searcher.run("arma", lang: "grc", word: true, limit: 1).map(&:urn)
        end
      end
      probes = reads.select { |sql| sql.include?("FROM `passages`") && sql.include?("`passages`.`id` IN") }
      refute_empty probes
      probes.each do |sql|
        refute_includes sql, PROBED_LANGUAGE, "the language left the catalogue side"
        refute(plan_of(sql).any? { |step| step.include?("passages_language_index") }, plan_of(sql).inspect)
      end
      assert(index_reads.any? { |sql| sql.include?("language :") }, "the language rides in the MATCH")
      assert(index_reads.select { |sql| sql.include?("bm25") }.none? { |sql| sql.include?("language :") },
             "the rank reads no language token")
    end
  end
end
