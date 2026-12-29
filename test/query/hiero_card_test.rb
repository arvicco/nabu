# frozen_string_literal: true

require "test_helper"

module Query
  # Nabu::Query::HieroCard (P65-2): the Egyptian sign desk card — one sign
  # in (glyph or Gardiner-style code), the Unikemet identity out (catalog
  # code, description, function, phonetic value, the JSesh/Hieroglyphica/
  # IFAO concordances, core-vs-legacy), plus an "in the wild" panel counting
  # the sign's Gardiner code across held aes hiero_inventar annotations —
  # semicolon-bounded (N35 must never count N35A). The honesty rule binds:
  # absent upstream fields are absent sections; no catalog → no panel.
  class HieroCardTest < Minitest::Test
    include StoreTestDB

    SIGNS = Nabu::Hieroglyphs.load(File.join(Nabu::TestSupport.fixtures("unikemet"), "Unikemet.txt"))

    OVERLAY = Nabu::EdubbaOverlay.new(Nabu::TestSupport.fixtures("edubba-overlay"))

    JSESH = Nabu::JseshSigns.load(File.join(Nabu::TestSupport.fixtures("jsesh-signs"), "signs_description.xml"))

    def card_for(input, catalog: nil, overlay: nil)
      Nabu::Query::HieroCard.new(hieroglyphs: SIGNS, catalog: catalog, overlay: overlay).run(input)
    end

    def jsesh_card_for(input)
      Nabu::Query::HieroCard.new(hieroglyphs: SIGNS, jsesh: JSESH).run(input)
    end

    # P72-6: the Edubba didactic overlay joins on the JSESH Gardiner code
    # (their contract said `cat`, but our cat is the Gardiner-PLUS
    # G-12-002 shape — the correction is relayed); the section carries
    # the attribution line and rides the JSON contract additively.
    def test_didactic_overlay_joins_on_the_jsesh_code_with_attribution
      result = card_for("G43", overlay: OVERLAY)
      didactic = result.card.didactic
      assert_equal "chick", didactic["keyword"]
      assert_equal "sound", didactic["voice_kind"]
      assert_equal ["Z7"], didactic["confusables"]
      assert_equal Nabu::EdubbaOverlay::ATTRIBUTION, didactic["attribution"]
      assert_match(%r{edubba\.ac/hieroglyphs/addenda/signs/g43/}, didactic["link"])

      payload = Nabu::Query::HieroCard.json_payload(result)
      assert_equal "chick", payload.dig("card", "didactic", "keyword"),
                   "the overlay rides the frozen JSON contract as an additive key"
    end

    def test_no_overlay_module_means_no_didactic_section_never_an_error
      assert_nil card_for("G43").card.didactic
    end

    def test_a_glyph_resolves_to_its_card
      card = card_for("𓅃").card
      assert_equal "𓅃", card.glyph
      assert_equal "U+13143", card.codepoint
      assert_equal "G-12-002", card.cat
      assert_equal "G5", card.jsesh
      assert_equal "A falcon.", card.desc
      assert_equal "Logogram (Horus)", card.func
      assert_equal "ḥr", card.fval
      assert_equal({}, card.corpus, "no catalog handle → the corpus panel is absent")
    end

    def test_a_gardiner_code_resolves_to_the_same_card
      assert_equal "U+13143", card_for("G5").card.codepoint
      assert_equal "U+13216", card_for("N35").card.codepoint
    end

    def test_unknown_input_is_an_empty_result
      assert_nil card_for("Z99").card
      assert_nil card_for("𓀁").card, "a hieroglyph outside the held file resolves to nothing"
    end

    # The JSesh sign-description panel joins on the card's JSesh code: MdC
    # values, variant relations both ways, parts both ways, tags, notes,
    # and its attribution line. Absent module → no panel.
    def test_the_jsesh_panel_joins_on_the_code
      panel = jsesh_card_for("𓀀").card.jsesh_sign
      assert_equal "A1", panel["code"]
      assert_equal [{ "value" => "i", "type" => "ideogram", "use" => "keyboard" },
                    { "value" => "z", "type" => "ideogram", "use" => "palette" }], panel["values"]
      assert_equal %w[A1A A1B], panel["variants"]
      assert_equal %w[A77], panel["part_of"]
      assert_equal ["seated", "holding nothing"], panel["tags"]
      assert panel["descriptions"]["en"].start_with?("A1-+l has various values")
      assert_includes panel["attribution"], "CC BY 4.0"
      g43 = jsesh_card_for("G43").card.jsesh_sign
      assert_equal [{ "code" => "Z7", "similar" => true, "linguistic" => "full" }], g43["variant_of"]
    end

    def test_no_jsesh_module_means_no_jsesh_panel
      assert_nil card_for("G43").card.jsesh_sign
    end

    # A JSesh code Unicode never encoded (A1A) still gets a card on the
    # code lane: the Unikemet fields are null, the JSesh panel carries it.
    def test_a_jsesh_only_code_gets_a_card_without_unikemet_fields
      card = jsesh_card_for("A1A").card
      refute_nil card
      assert_nil card.glyph
      assert_nil card.codepoint
      assert_nil card.cat
      assert_equal "A1A", card.jsesh
      assert_equal [{ "code" => "A1", "similar" => true, "linguistic" => "partial" }],
                   card.jsesh_sign["variant_of"]
      assert_nil jsesh_card_for("Z99").card, "a code neither file holds is still nothing"
      assert_nil card_for("A1A").card, "without the JSesh module the code stays unresolved"
    end

    # JSesh's extended codes fall outside the Gardiner CODE shape
    # (US1Z100EXT, Aa13VARA, G1000, nTrw, nn): they are codes because the
    # held file names them — an exact-key check, never a looser pattern —
    # so a code-like string the file lacks and a plain Latin word both
    # stay "not a sign".
    def test_extended_jsesh_codes_get_a_card_by_exact_membership
      %w[US1Z100EXT Aa13VARA G1000 nTrw nn].each do |code|
        card = jsesh_card_for(code).card
        refute_nil card, "#{code} answers a card"
        assert_equal code, card.jsesh
        assert_equal code, card.jsesh_sign["code"]
        assert Nabu::Query::HieroCard.code?(code, hieroglyphs: SIGNS, jsesh: JSESH)
      end
      assert_equal [{ "code" => "G43", "similar" => true, "linguistic" => "other" }],
                   jsesh_card_for("G1000").card.jsesh_sign["variant_of"]
      %w[US1Z999EXT nTr amor water].each do |text|
        assert_nil jsesh_card_for(text).card, "#{text} is not a sign"
        refute Nabu::Query::HieroCard.code?(text, hieroglyphs: SIGNS, jsesh: JSESH)
      end
      assert Nabu::Query::HieroCard.code?("Z99", hieroglyphs: SIGNS), "the Gardiner shape stays a code shape"
      refute Nabu::Query::HieroCard.code?("nTrw", hieroglyphs: SIGNS), "no JSesh module, no extended codes"
    end

    def test_the_corpus_panel_counts_aes_hiero_inventar_semicolon_bounded
      db = store_test_db
      load_aes_fixture(db)
      corpus = card_for("N35", catalog: db).card.corpus
      assert_equal 18, corpus["signs"],
                   "N35 tokens across the aes fixture (12 tuebingerstelen + 6 sawlit, " \
                   "counted from the raw JSON 2026-08-09 — and never N35A)"
      assert_operator corpus["passages"], :>, 0
      assert_operator corpus["signs"], :>=, corpus["passages"]
    ensure
      db&.disconnect
    end

    # P97-4: tla-hf's hieroglyph annotations ride a DIFFERENT key
    # ("hieroglyphs": glyph runs + inline <g>CODE</g> escapes) than
    # aes's semicolon-bounded hiero_inventar — the panel counts both.
    def test_the_corpus_panel_counts_tla_hf_glyph_runs
      db = store_test_db
      load_tla_hf_fixture(db)
      corpus = card_for("N35", catalog: db).card.corpus
      assert_equal 17, corpus["signs"],
                   "𓈖 occurrences across the fixture rows (recounted 2026-09-29 — " \
                   "the P108-7 earlier-egyptian fixture adds 4)"
      assert_equal 6, corpus["passages"], "the earlier-egyptian fixture adds two 𓈖-bearing rows"
    ensure
      db&.disconnect
    end

    def test_the_corpus_panel_counts_tla_hf_inline_g_codes
      db = store_test_db
      load_tla_hf_fixture(db)
      corpus = card_for("N46", catalog: db).card.corpus
      assert_equal 1, corpus["signs"], "the <g>N46</g> no-codepoint escape counts as the sign"
      assert_equal 1, corpus["passages"]
    ensure
      db&.disconnect
    end

    # P103-2 (the AED seam): the third counted source is PRECOMPILED —
    # the hiero_postings table (the canonical/aed per-text walk), read
    # as one row per card and reported under its own additive keys
    # (text grain, never conflated with the passage-grain counts).
    def test_the_corpus_panel_reads_aed_hiero_postings
      db = store_test_db
      db[:hiero_postings].insert(glyph: "𓈖", texts: 42, signs: 1_311)
      corpus = card_for("N35", catalog: db).card.corpus
      assert_equal 42, corpus["aed_texts"]
      assert_equal 1_311, corpus["aed_signs"]
    ensure
      db&.disconnect
    end

    # The finer AED grain: word-token attestations and damaged
    # (<unclear>) occurrences ride as further additive keys.
    def test_the_aed_panel_carries_word_and_damaged_grain
      db = store_test_db
      db[:hiero_postings].insert(glyph: "𓈖", texts: 42, signs: 1_311, words: 1_200, unclear: 57)
      corpus = card_for("N35", catalog: db).card.corpus
      assert_equal 1_200, corpus["aed_words"]
      assert_equal 57, corpus["aed_unclear"]

      out, = capture_io { Nabu::CLI.new.send(:print_hiero_card, card_for("N35", catalog: db)) }
      assert_match(/1311 sign\(s\) in 1200 word\(s\) across 42 text\(s\), 57 damaged \(aed/, out)
    ensure
      db&.disconnect
    end

    # A sign AED never writes as a codepoint (a later Unikemet
    # assignment, or a member of a spelling lacking Unicode) reaches the
    # census only through its Gardiner-coded "Keine Entsprechung" notes:
    # with no glyph row, the card reads the code-keyed row instead.
    def test_the_aed_panel_falls_back_to_the_code_keyed_row
      db = store_test_db
      db[:hiero_postings].insert(code: "N35", texts: 3, signs: 7, words: 6, unclear: 1)
      corpus = card_for("N35", catalog: db).card.corpus
      assert_equal [3, 7, 6, 1], corpus.values_at("aed_texts", "aed_signs", "aed_words", "aed_unclear")
      refute corpus.key?("aed_coded_texts"), "the one row is the card's row, not a second one"
    ensure
      db&.disconnect
    end

    # A sign AED writes both ways (N35 live: 2,025 texts as 𓈖, 443 as the
    # coded note N35) shows both rows: the glyph row under the aed_ keys,
    # the coded row beside it under aed_coded_ keys (occurrences are one or
    # the other; texts may hold both, so the two are never summed).
    def test_a_sign_with_both_rows_shows_both
      db = store_test_db
      db[:hiero_postings].insert(glyph: "𓈖", texts: 42, signs: 1_311, words: 1_200, unclear: 57)
      db[:hiero_postings].insert(code: "N35", texts: 3, signs: 7, words: 6, unclear: 1)
      card = card_for("N35", catalog: db)
      corpus = card.card.corpus
      assert_equal 42, corpus["aed_texts"]
      assert_equal [3, 7, 6, 1, "N35"],
                   corpus.values_at("aed_coded_texts", "aed_coded_signs", "aed_coded_words", "aed_coded_unclear",
                                    "aed_coded_code")
      out, = capture_io { Nabu::CLI.new.send(:print_hiero_card, card) }
      assert_includes out, "across 42 text(s), 57 damaged (aed hieroglyph transcriptions); 7 more sign(s) " \
                           "in 6 word(s) across 3 text(s), 1 damaged, written as the code N35"
    ensure
      db&.disconnect
    end

    def test_the_aed_panel_is_absent_without_a_row_or_a_codepoint
      db = store_test_db
      load_aes_fixture(db)
      corpus = card_for("N35", catalog: db).card.corpus
      refute corpus.key?("aed_texts"), "no postings row → no aed keys, never zero-filled"
    ensure
      db&.disconnect
    end

    def test_the_corpus_panel_sums_across_both_sources
      db = store_test_db
      load_aes_fixture(db)
      load_tla_hf_fixture(db)
      corpus = card_for("N35", catalog: db).card.corpus
      assert_equal 35, corpus["signs"], "18 aes hiero_inventar tokens + 17 tla-hf glyphs"
    ensure
      db&.disconnect
    end

    # A multi-coded sign (U+130C8 "D66 D245", space-delimited per UAX #57):
    # either code reaches the one sign, and the corpus panel counts every
    # code the sign carries — each is a spelling of this sign, never a
    # second sign, so no annotation is counted twice.
    def test_a_multi_coded_sign_answers_either_code_and_counts_them_all
      assert_equal "U+130C8", card_for("D66").card.codepoint
      assert_equal "U+130C8", card_for("D245").card.codepoint
      assert_equal "U+130C8", card_for("𓃈").card.codepoint

      db = store_test_db
      insert_aes_passage(db, "D66;N35;D245;D66")
      assert_equal({ "passages" => 1, "signs" => 3 }, card_for("D245", catalog: db).card.corpus)
      db[:hiero_postings].insert(code: "D245", texts: 2, signs: 5, words: 4, unclear: 0)
      assert_equal 2, card_for("D66", catalog: db).card.corpus["aed_texts"],
                   "the code-keyed AED row is found under any of the sign's codes"
    ensure
      db&.disconnect
    end

    # Unicode 18 moved nine JSesh codes to another codepoint and dropped
    # seven: corpora annotated under the 17.0 pairing still count F10 as
    # U+13108's code while the glyph-keyed AED row counts the glyph. The
    # card of every sign concerned says so in one line, from a declared
    # table — the old holder, the new holder, and a dropped code's card.
    def test_a_moved_or_dropped_code_is_noted_on_the_card
      moved = "code F10 pointed at U+13108 before Unicode 18 (now U+13B83)"
      assert_equal [moved], card_for("F10").card.code_history
      assert_equal "U+13B83", card_for("F10").card.codepoint
      assert_equal [moved], card_for("𓄈").card.code_history, "U+13108, the 17.0 holder of F10"
      assert_nil card_for("𓄈").card.jsesh, "U+13108 carries no JSesh code at 18.0"
      assert_equal ["code B7 pointed at U+13057 before Unicode 18 (no codepoint carries it now)"],
                   card_for("𓁗").card.code_history
      assert_nil card_for("G5").card.code_history, "an unchanged sign carries no note"

      payload = Nabu::Query::HieroCard.json_payload(card_for("F10"))
      assert_equal [moved], payload.dig("card", "code_history"), "an additive key on the JSON contract"
      out, = capture_io { Nabu::CLI.new.send(:print_hiero_card, card_for("F10")) }
      assert_includes out, "note: #{moved}"
    end

    # A dropped code JSesh still describes answers a code-only card; the
    # note rides it too (a JSesh stand-in holding just the code).
    def test_a_dropped_code_on_the_code_lane_carries_the_note
      b7 = Nabu::JseshSigns::Sign.new(code: "B7", always_display: false, variant_of: [], variants: [],
                                      contains: [], part_of: [], values: [], tags: [], descriptions: {})
      jsesh = Struct.new(:sign) do
        def sign_for_code(code) = code == sign.code ? sign : nil
        def code?(code) = code == sign.code
      end.new(b7)
      card = Nabu::Query::HieroCard.new(hieroglyphs: SIGNS, jsesh: jsesh).run("B7").card
      assert_nil card.codepoint
      assert_equal ["code B7 pointed at U+13057 before Unicode 18 (no codepoint carries it now)"],
                   card.code_history
    end

    # The table is the diff of the two releases' kEH_JSesh tokens: every
    # 18.0 target it names carries the code in the held fixture.
    def test_the_code_history_table_agrees_with_the_held_file
      table = Nabu::Query::HieroCard::CODE_HISTORY
      assert_equal 16, table.size, "9 moved + 7 dropped"
      assert_equal 9, table.count(&:now)
      %w[F10 B7].each { |code| assert(table.any? { |row| row.code == code }, code) }
      assert_nil SIGNS.sign_for_code("B7"), "B7 names no codepoint at 18.0"
      assert_equal "U+13B83", SIGNS.sign_for_code("F10").codepoint
    end

    def test_the_json_payload_carries_the_card_and_absent_fields_as_null
      payload = Nabu::Query::HieroCard.json_payload(card_for("𓅃"))
      card = payload["card"]
      assert_equal "U+13143", card["codepoint"]
      assert_equal "G5", card["jsesh"]
      assert_equal "ḥr", card["fval"]
      assert_nil card["alt_seq"]
      assert card.key?("jsesh_sign"), "the JSesh panel key rides the contract additively"
      assert_nil card["jsesh_sign"]
      empty = Nabu::Query::HieroCard.json_payload(card_for("Z99"))
      assert_nil empty["card"]
    end

    private

    # One aes-shaped passage whose hiero_inventar carries +inventar+ (the
    # semicolon-joined code string the aes adapter writes).
    def insert_aes_passage(catalog, inventar)
      source = catalog[:sources].insert(slug: "aes", name: "AES", adapter_class: "Nabu::Adapters::Aes",
                                        license_class: "attribution")
      doc = catalog[:documents].insert(source_id: source, urn: "urn:nabu:aes:t", title: "t", language: "egy",
                                       content_sha256: "0", revision: 1, withdrawn: false)
      catalog[:passages].insert(document_id: doc, urn: "urn:nabu:aes:t:1", sequence: 0, language: "egy",
                                text: "x", text_normalized: "x", content_sha_raw: "0", revision: 1,
                                withdrawn: false, annotations_json: JSON.generate("hiero_inventar" => inventar))
    end

    def load_tla_hf_fixture(catalog)
      source = Nabu::Store::Source.create(
        slug: "tla-hf", name: "TLA HF", adapter_class: "Nabu::Adapters::TlaHf",
        license_class: "attribution"
      )
      adapter = Nabu::Adapters::TlaHf.new
      loader = Nabu::Store::Loader.new(db: catalog, source: source)
      adapter.discover(Nabu::TestSupport.fixtures("tla-hf")).each do |ref|
        loader.load([adapter.parse(ref)], full: false)
      end
    end

    def load_aes_fixture(catalog)
      source = Nabu::Store::Source.create(
        slug: "aes", name: "AES", adapter_class: "Nabu::Adapters::Aes",
        license_class: "attribution"
      )
      adapter = Nabu::Adapters::Aes.new
      loader = Nabu::Store::Loader.new(db: catalog, source: source)
      adapter.discover(Nabu::TestSupport.fixtures("aes")).each do |ref|
        loader.load([adapter.parse(ref)], full: false)
      end
    end
  end
end
