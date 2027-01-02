# frozen_string_literal: true

require "test_helper"

module Query
  # Nabu::Query::ColonialSpelling and its seam in Search: the reader types a
  # text as printed transcriptions give it and reaches the held text in
  # Parra's letters (Popol Wuj, the Annals of the Cakchiquels) or in the
  # LANGAS editors' normalised Quechua transliteration. The stored texts
  # below are the held passages verbatim.
  class ColonialSpellingTest < Minitest::Test
    include StoreTestDB

    COLONIAL = Nabu::Query::ColonialSpelling
    POPOL_WUJ_OPENING = "ARE V XE OHER Ꜩih varal Quiche vbi."
    ANNALS_9 = "Ha ꜭa ꜯutuhile ri nabey vuk amaꜫ ok xpe pa Tulan xeꜭiz nape ri vuk amaꜫ ꜭateꜭa ok xoh pe oh " \
               "ahlabal, que cha."
    HUAROCHIRI_2 = "Runa Indio ñiŝqap machunkuna ñawpa pacha qillqakta yaĉanman karqan chayqa, hinantin " \
                   "kawsaŝqankunapaŝ manam kanankamapaŝ chinkaykuq hinachu kanman."

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
    end

    def teardown
      @fulltext.disconnect
    end

    # -- the readings themselves -------------------------------------------

    def test_the_standard_letters_are_read_as_the_parra_letters
      assert_includes COLONIAL.parra_forms("oher tzih"), "oher ꜩih"
      assert_includes COLONIAL.parra_forms("tz'utujil"), "ꜯutujil"
      assert_includes COLONIAL.parra_forms("tzʼutujil"), "ꜯutujil"
      assert_includes COLONIAL.parra_forms("qʼaqʼ"), "ꜫaꜫ"
      assert_includes COLONIAL.parra_forms("k'ux"), "ꜭux"
      assert_includes COLONIAL.parra_forms("kux"), "ꜭux", "the glottal mark left off, as printed editions do"
      assert_includes COLONIAL.parra_forms("kitzih"), "kitzih".sub("k", "ꜭ"),
                      "every combination: one place read, the other kept"
      assert_includes COLONIAL.parra_forms("are u xe oher tzih"), "are v xe oher ꜩih",
                      "a word opening in u is held with v"
      refute_includes COLONIAL.parra_forms("oher tzih"), "oher tzih", "the query as typed is not repeated"
      assert_empty COLONIAL.parra_forms("are xe oher"), "no standard-letter place, no reading"
      assert_empty COLONIAL.parra_forms('"oher tzih"'), "a phrase query is the reader's own syntax"
    end

    def test_quiche_is_not_read_as_a_tresillo
      refute(COLONIAL.parra_forms("quiche").any? { |form| form.include?("ꜫ") },
             "qu is the Spanish spelling of k, not the uvular")
    end

    def test_a_hit_in_parra_letters_is_spelled_out_in_the_standard_letters
      assert_equal "ARE V XE OHER Tzih varal Quiche vbi.", COLONIAL.parra_reading(POPOL_WUJ_OPENING)
      assert_equal "kʼa tzʼutuhile amaqʼ", COLONIAL.parra_reading("ꜭa ꜯutuhile amaꜫ")
      assert_nil COLONIAL.parra_reading("are xe oher"), "no Parra letter, no reading line"
    end

    def test_colonial_quechua_spellings_reach_the_transliteration
      assert_includes COLONIAL.quechua_candidates("machoncuna"), "machunkuna"
      assert_includes COLONIAL.quechua_candidates("ñaupa"), "nawpa"
      assert_includes COLONIAL.quechua_candidates("quillcacta"), "qillqakta"
      assert_includes COLONIAL.quechua_candidates("yachanman"), "yaƈanman",
                      "ch → ĉ, written as its index letter ƈ, as the index folds Quechua"
      refute_includes COLONIAL.quechua_candidates("yachanman"), "yacanman", "ĉ is never folded to c"
      assert_includes COLONIAL.quechua_candidates("yndio"), "indio"
      assert_includes COLONIAL.quechua_candidates("huaca"), "waka"
      assert_includes COLONIAL.quechua_candidates("cauçay"), "kawsay"
    end

    def test_only_spellings_the_index_holds_are_kept
      held = { "machunkuna" => 4, "nawpa" => 9, "pacha" => 40 }
      forms = COLONIAL.quechua_forms("machoncuna ñaupa pacha", frequencies: ->(terms) { held.slice(*terms) })
      assert_equal ["machunkuna nawpa pacha"], forms
      assert_empty COLONIAL.quechua_forms("machoncuna", frequencies: ->(_terms) {}),
                   "no vocabulary to consult, no expansion"
      assert_empty COLONIAL.quechua_forms("pacha", frequencies: ->(terms) { held.slice(*terms) }),
                   "a word already in the transliteration's spelling adds nothing"
    end

    def test_the_expansion_stays_bounded
      many = ->(terms) { terms.to_h { |term| [term, 1] } }
      forms = COLONIAL.quechua_forms("quillcacta machoncuna yachanman cauçay", frequencies: many)
      assert_operator forms.size, :<=, COLONIAL::MAX_VARIANTS
      assert_operator COLONIAL.parra_forms("tzkqtzkqtzkq").size, :<=, COLONIAL::MAX_VARIANTS
    end

    # -- through Search ----------------------------------------------------

    def test_the_popol_wuj_opening_is_found_from_the_printed_transcription
      seed
      assert_equal %w[urn:nabu:popolwuj:ximenez:p01], search("oher tzih", source: "popolwuj").map(&:urn)
      assert_equal %w[urn:nabu:popolwuj:ximenez:p01], search("are u xe oher tzih", lang: "quc").map(&:urn)
      assert_equal %w[urn:nabu:brinton:annals:9], search("tz'utuhile amaq'", source: "brinton").map(&:urn)
    end

    # Modern K'iche' spelling (the Guatemalan academy's alphabet): j where
    # the colonial text writes h, w where it writes v or u. The held K'iche'
    # and Kaqchikel hold no w at all (1 passage in 155, 0 in 229) and j only
    # in Spanish words.
    def test_the_modern_spelling_is_read_as_the_colonial
      assert_includes COLONIAL.parra_forms("ojer tzij waral"), "oher ꜩih varal"
      assert_includes COLONIAL.parra_forms("ajaw"), "ahau"
    end

    # Library-wide, the Parra reading is tried only in forms that carry a
    # Parra letter in a word the index holds: the letters occur only in the
    # two colonial Mayan shelves (and as the tz ligature of early German
    # print, which reads the same), so such a form cannot reach other
    # text; a query with no held Parra word is left as typed.
    def test_library_wide_only_held_forms_with_a_parra_letter_are_kept
      held = { "oher" => 3, "ꜩih" => 40, "varal" => 12 }
      lookup = ->(terms) { held.slice(*terms) }
      assert_equal ["oher ꜩih varal"], COLONIAL.parra_held_forms("ojer tzij waral", frequencies: lookup)
      assert_empty COLONIAL.parra_held_forms("ojer waral", frequencies: lookup),
                   "no Parra letter in any held reading: nothing is tried library-wide"
      assert_empty COLONIAL.parra_held_forms("king", frequencies: lookup), "ꜭing is not held"
      assert_empty COLONIAL.parra_held_forms("ojer tzij", frequencies: ->(_terms) {}),
                   "no vocabulary to consult, no expansion"
    end

    def test_the_popol_wuj_opening_is_found_library_wide_in_modern_spelling
      seed
      add("decoy", "urn:nabu:decoy:1", "spa", "oher tzih varal, dixo", "1")
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
      assert_equal %w[urn:nabu:popolwuj:ximenez:p01], search("ojer tzij waral").map(&:urn)
      assert_equal %w[urn:nabu:popolwuj:ximenez:p01], search("ojer tzij waral", source: "popolwuj").map(&:urn)
      assert_includes search("oher tzih").map(&:urn), "urn:nabu:popolwuj:ximenez:p01"
    end

    # The hit's snippet marks the word the reading matched in Parra's
    # letters (Ꜩih for tzih), so the hit never says "outside this window"
    # of a word the window shows.
    def test_the_snippet_marks_the_word_read_in_parra_letters
      seed
      hit = search("oher tzih").find { |result| result.urn == "urn:nabu:popolwuj:ximenez:p01" }
      assert_equal "ARE V XE ⟪OHER⟫ ⟪Ꜩih⟫ varal Quiche vbi.", hit.snippet
      assert_empty hit.elsewhere
    end

    def test_the_huarochiri_opening_is_found_from_the_manuscript_spelling
      seed
      assert_equal %w[urn:nabu:langas:59:2], search("machoncuna ñaupa pacha", source: "langas").map(&:urn)
      assert_equal %w[urn:nabu:langas:59:2], search("Runa yndio ñiscap machoncuna", lang: "qwc").map(&:urn)
      assert_empty search("machoncuna ñaupa pacha"), "never unscoped"
    end

    # The transliteration's ĉ and ŝ are letters of their own inside the
    # index (Normalize::KEPT_LETTERS): pacha read as paĉa no longer meets
    # the colonial vocabularies' "Paça" and "paça" (folded paca), and a
    # query spelt with ĉ finds only ĉ. The two entries are held LANGAS
    # passages verbatim (urn:nabu:langas:57:3352, urn:nabu:langas:104:2814).
    def test_the_transliterations_c_circumflex_is_kept_apart_from_c_and_c_cedilla
      seed
      add("langas", "urn:nabu:langas:57", "qwc", "+ Paça.", "3352")
      add("langas", "urn:nabu:langas:104", "qwc", "Passa,o paça", "2814")
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
      assert_equal %w[urn:nabu:langas:59:2], search("pacha", source: "langas").map(&:urn)
      assert_equal %w[urn:nabu:langas:59:2], search("yaĉanman", source: "langas").map(&:urn)
      assert_equal %w[urn:nabu:langas:59:2], search("kawsaŝqankunapaŝ", lang: "qwc").map(&:urn)
      assert_empty search("paĉa", source: "langas"), "ĉ meets neither c nor ç"
      assert_equal %w[urn:nabu:langas:59:2], search("ñiscap", source: "langas").map(&:urn),
                   "the colonial s is read as the transliteration's ŝ"
      assert_equal %w[urn:nabu:langas:104:2814 urn:nabu:langas:57:3352],
                   search("paça", source: "langas").map(&:urn).sort, "ç is still folded with c"
    end

    private

    def search(query, **)
      Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext).run(query, **)
    end

    def seed
      add("popolwuj", "urn:nabu:popolwuj:ximenez", "quc", POPOL_WUJ_OPENING, "p01")
      add("brinton", "urn:nabu:brinton:annals", "cak", ANNALS_9, "9")
      add("langas", "urn:nabu:langas:59", "qwc", HUAROCHIRI_2, "2")
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
    end

    def add(slug, doc_urn, language, text, suffix)
      source = Nabu::Store::Source.find(slug: slug) ||
               Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: "TestAdapter", license_class: "open")
      document = Nabu::Store::Document.create(source_id: source.id, urn: doc_urn, title: slug, language: language,
                                              content_sha256: "x", revision: 1, withdrawn: false)
      Nabu::Store::Passage.create(
        document_id: document.id, urn: "#{doc_urn}:#{suffix}", sequence: 0, language: language, text: text,
        text_normalized: Nabu::Normalize.search_form(text, language: language),
        content_sha_raw: "x", revision: 1, withdrawn: false
      )
    end
  end
end
