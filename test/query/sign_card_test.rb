# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

module Query
  # Nabu::Query::SignCard (P65-1): the cuneiform sign desk card — one sign
  # in (glyph, name, or value spelling), the full held identity out: name /
  # uname / codepoints, the @list print concordances (MZL/LAK/HZL/…),
  # values by %lang, the CDLI meaning glosses, variant forms, the form_of
  # parent. NO new source: everything re-joins the held OSL (CC0) + the
  # cdli_sign_readings.tsv riding in its 00etc. The `nabu char` honesty
  # rule binds here too: an absent shelf (no readings file, no fulltext)
  # yields an absent section, never "—". Ambiguous value input lists ALL
  # candidates, never one silently (the `nabu signs` contract).
  class SignCardTest < Minitest::Test
    include StoreTestDB

    SIGN_LIST = Nabu::SignList.load(File.join(Nabu::TestSupport.fixtures("osl"), "osl.asl"))
    READINGS = Nabu::CdliSignReadings.load(
      File.join(Nabu::TestSupport.fixtures("osl"), "00etc", "cdli_sign_readings.tsv")
    )

    def card_for(input, readings: READINGS)
      Nabu::Query::SignCard.new(sign_list: SIGN_LIST, readings: readings).run(input)
    end

    # -- the three input lanes -----------------------------------------------

    def test_a_glyph_resolves_to_its_sign_card
      result = card_for("𒋀")
      card = result.card
      assert_equal "ŠEŠ", card.name
      assert_equal "CUNEIFORM SIGN SHESH", card.uname
      assert_equal ["U+122C0"], card.codepoints
      assert_equal "𒋀", card.glyph
      assert_equal "o0002834", card.oid
      refute card.deprecated
      assert_empty card.corpus, "no fulltext handle → the corpus panel is absent, never \"—\""
    end

    def test_a_name_resolves_folded_or_not
      assert_equal "ŠEŠ", card_for("ŠEŠ").card.name
      assert_equal "ŠEŠ", card_for("SZESZ").card.name, "C-ATF ASCII names fold on the way in"
      assert_equal "|ŠEŠ.AB|", card_for("|SZESZ.AB|").card.name
    end

    def test_a_value_resolves_folded_through_the_sign_list
      result = card_for("uri5")
      assert_equal "|ŠEŠ.AB|", result.card.name
      assert_equal %w[U+122C0 U+1200A], result.card.codepoints
    end

    # The sign list writes a part of a compound that Unicode does not
    # encode as a Latin X (|AN.GU×KAK|: @useq x1202D.X, @ucun 𒀭X — the
    # block byte-verbatim from osl.asl). The card shows the encoded part,
    # never the letter as a character or a code point of the sign, says
    # the glyph is partial, and searches the sign by its name (its glyph
    # alone would be AN).
    PARTIAL_BLOCK = "@sign |AN.GU×KAK|\n@oid\to0221929\n@inote\tadmin/ed3b\n@useq\tx1202D.X\n" \
                    "@ucun\t𒀭X\n@v\tušanₓ\n@end sign\n"

    def test_a_glyph_part_the_sign_list_writes_as_x_is_no_character_of_the_card
      Dir.mktmpdir do |dir|
        path = File.join(dir, "osl.asl")
        File.write(path, PARTIAL_BLOCK)
        result = Nabu::Query::SignCard.new(sign_list: Nabu::SignList.load(path)).run("|AN.GU×KAK|")
        card = result.card
        assert_equal "𒀭", card.glyph
        assert_equal ["U+1202D"], card.codepoints
        assert card.glyph_partial
        assert_equal "U+1202D + an unencoded part", Nabu::Query::SignCard.codepoint_label(card)
        assert_equal "|AN.GU×KAK|", Nabu::Query::SignCard.search_term(card)
        record = Nabu::Query::SignCard.json_payload(result)["card"]
        assert_equal "𒀭", record["glyph"]
        assert_equal ["U+1202D"], record["codepoints"]
        assert_equal true, record["glyph_partial"]
      end
    end

    def test_a_whole_glyph_keeps_its_label_and_search_term
      card = card_for("|SZESZ.AB|").card
      refute card.glyph_partial
      assert_equal "U+122C0 U+1200A", Nabu::Query::SignCard.codepoint_label(card)
      assert_equal "𒋀𒀊", Nabu::Query::SignCard.search_term(card)
      refute Nabu::Query::SignCard.json_payload(card_for("ŠEŠ"))["card"].key?("glyph_partial")
    end

    # -- the card sections ---------------------------------------------------

    def test_list_concordances_group_by_list_and_exclude_the_unicode_entry
      lists = card_for("ŠEŠ").card.lists
      assert_equal ["535"], lists["MZL"]
      assert_equal ["079"], lists["HZL"]
      assert_equal ["032"], lists["LAK"]
      assert_equal ["331"], lists["SLLHA"]
      refute lists.key?("U"), "the @list U+122C0 codepoint line is identity, not a concordance"
    end

    def test_values_carry_language_qualifiers_and_deprecation
      values = card_for("|AN.SAG@g|").card.values
      akk = values.find { |v| v.value == "ṣillu" }
      assert_equal "akk", akk.language
      deprecated = card_for("AK").card.values.find { |v| v.value == "aŋ" }
      assert deprecated.deprecated, "@v- values stay on the card, marked — texts using them exist"
    end

    def test_the_cdli_glosses_section_joins_by_sign_name
      glosses = card_for("ŠEŠ").card.glosses
      assert_equal "n. brother", glosses.find { |g| g.reading == "šeš" }.meaning
      assert_empty card_for("ŠEŠ", readings: nil).card.glosses,
                   "no readings shelf → absent section, never an error"
    end

    def test_forms_ride_the_parent_card_and_a_form_names_its_parent
      card = card_for("|ŠEŠ.KI|").card
      assert_includes card.forms.map(&:name), "|ŠEŠ.NA|"
      form_result = card_for("|ŠEŠ.NA|")
      assert_equal "|ŠEŠ.NA|", form_result.card.name
      assert_equal "|ŠEŠ.KI|", form_result.card.parent, "a form card names its owning sign"
    end

    # -- the list-number lane (P65 gate feedback, item 1) ------------------------

    def test_a_qualified_list_number_is_a_deterministic_card
      assert_equal "ŠEŠ", card_for("MZL535").card.name
      assert_equal "AK", card_for("MZL127").card.name
    end

    def test_a_bare_list_number_unique_across_lists_is_still_one_card
      assert_equal "ŠEŠ", card_for("32").card.name,
                   "32 matches ŠEŠ twice (LAK032, KWU032) — one sign, one card"
    end

    def test_a_bare_list_number_shared_by_signs_lists_candidates_with_via
      result = card_for("70")
      assert_nil result.card
      assert_equal [%w[AK ASY070], ["|IGI.DIB|", "RSP070"]],
                   result.candidates.map { |c| [c.name, c.via] },
                   "each candidate names WHICH list token matched"
    end

    def test_the_json_candidates_carry_via_present_only
      payload = Nabu::Query::SignCard.json_payload(card_for("70"))
      assert_equal "ASY070", payload["candidates"].first["via"]
      ambiguous = Nabu::Query::SignCard.json_payload(card_for("idₓ"))
      refute ambiguous["candidates"].first.key?("via"), "via is present-only — value lanes have none"
    end

    # -- the ASCII-x subscript fold (P65 gate feedback, item 2) ------------------

    def test_a_trailing_ascii_x_folds_to_the_subscript_on_miss
      result = card_for("idx")
      assert_equal ["|A.BARA₂|", "|UD.ŠEŠ.KI|"], result.candidates.map(&:name),
                   "idx reaches idₓ's candidates (two in the fixture, six upstream)"
      assert_equal "ŠEŠ", card_for("zax").card.name, "zax → zaₓ"
    end

    # -- ambiguity + unknown -------------------------------------------------

    def test_an_ambiguous_value_lists_all_candidates_never_one_silently
      result = card_for("idₓ")
      assert_nil result.card
      assert_equal ["|A.BARA₂|", "|UD.ŠEŠ.KI|"], result.candidates.map(&:name)
    end

    def test_unknown_input_is_an_empty_result
      result = card_for("no-such-sign")
      assert_nil result.card
      assert_empty result.candidates
    end

    # -- the Wiktionary sense join (P68-2: the Q8 enrichment lands) ----------
    #
    # A catalog holding the wiktionary-sux shelf lends the card a senses
    # section: dictionary entries whose HEADWORD IS the sign's rendered
    # glyph (the 1,315-cuneiform-headword lane). No catalog / no shelf →
    # absent section, never "—".

    def test_the_card_joins_wiktionary_senses_by_glyph
      db = store_test_db
      source = Nabu::Store::Source.create(
        slug: "wiktionary-sux", name: "wsux", adapter_class: "Nabu::Adapters::WiktionarySux",
        license_class: "attribution"
      )
      adapter = Nabu::Adapters::WiktionarySux.new
      Nabu::Store::DictionaryLoader.new(db: db, source: source)
                                   .load_from(adapter, workdir: Nabu::TestSupport.fixtures("wiktionary-sux"))

      card = Nabu::Query::SignCard.new(sign_list: SIGN_LIST, readings: READINGS, catalog: db)
                                  .run("𒋀").card
      glosses = card.senses.map(&:gloss)
      assert_includes glosses, "brother"
      assert_includes card.senses.map(&:pos), "verb", "the multi-pos glyph carries every entry"

      payload = Nabu::Query::SignCard.json_payload(
        Nabu::Query::SignCard.new(sign_list: SIGN_LIST, readings: READINGS, catalog: db).run("𒋀")
      )
      sense = payload["card"]["senses"].find { |s| s["gloss"] == "brother" }
      assert_equal "noun", sense["pos"]
    ensure
      db&.disconnect
    end

    # The corpus panel: the holders of each value's spellings, as the
    # index's vocabulary counts them. The common spellings are counted in
    # forked shares of the index (TermFrequency#exact_frequencies — the
    # card of 𒀭 read d, an and der for 2.2 s one after another); the
    # panel is the same either way.
    def test_the_corpus_panel_counts_the_same_in_forked_shares
      db = store_test_db
      source = Nabu::Store::Source.create(slug: "open", name: "Open", adapter_class: "TestAdapter",
                                          license_class: "open")
      doc = Nabu::Store::Document.create(source_id: source.id, urn: "urn:d:1", title: "Doc", language: "sux",
                                         content_sha256: "x", revision: 1)
      ["ses lugal", "sis ses", "szesz ses", "sis"].each_with_index do |text, i|
        Nabu::Store::Passage.create(document_id: doc.id, urn: "urn:d:1:#{i}", sequence: i, language: "sux",
                                    text: text, text_normalized: text, content_sha_raw: "x", revision: 1)
      end
      Dir.mktmpdir("nabu-sign-corpus") do |dir|
        path = File.join(dir, "fulltext.sqlite3")
        writer = Nabu::Store.connect_fulltext(path)
        Nabu::Store::Indexer.rebuild!(catalog: db, fulltext: writer)
        writer.disconnect
        fulltext = Nabu::Store.connect_fulltext(path, readonly: true)
        begin
          panel = lambda do |counting|
            Nabu::Query::SignCard.new(sign_list: SIGN_LIST, fulltext: fulltext, counting: counting)
                                 .run("𒋀").card.corpus
          end
          one = panel.call({ workers: 1 })
          assert_equal({ "ses" => 3, "sis" => 2, "šeš" => 1 }, one,
                       "šeš is held as its ASCII spelling szesz; values with no holder are left out")
          assert_equal one, panel.call({ workers: 3, share_floor: 0, shares: 2 })
        ensure
          fulltext.disconnect
        end
      end
    ensure
      db&.disconnect
    end

    def test_no_catalog_means_an_absent_senses_section
      assert_empty card_for("ŠEŠ").card.senses
    end

    # -- the frozen JSON contract (Edubba consumes) --------------------------

    def test_the_json_payload_names_the_sign_and_its_sections
      payload = Nabu::Query::SignCard.json_payload(card_for("𒋀"))
      card = payload["card"]
      assert_equal "ŠEŠ", card["name"]
      assert_equal ["U+122C0"], card["codepoints"]
      assert_equal ["535"], card["lists"]["MZL"]
      plain = card["values"].find { |v| v["value"] == "šeš" }
      refute plain.key?("language"), "language/deprecated are present-only keys"
      gloss = card["glosses"].find { |g| g["reading"] == "šeš" }
      assert_equal "n. brother", gloss["meaning"]
      assert_equal [], payload["candidates"]
    end

    def test_the_json_payload_of_an_ambiguous_input_carries_candidates_only
      payload = Nabu::Query::SignCard.json_payload(card_for("idₓ"))
      assert_nil payload["card"]
      names = payload["candidates"].map { |c| c["name"] }
      assert_equal ["|A.BARA₂|", "|UD.ŠEŠ.KI|"], names
    end

    # -- the Edubba didactic panel (P77-8 — the hiero-card mold) --------

    OVERLAY = Nabu::EdubbaOverlay.new(Nabu::TestSupport.fixtures("edubba-overlay"))

    def test_the_didactic_panel_joins_the_overlay_by_osl_name
      result = Nabu::Query::SignCard.new(sign_list: SIGN_LIST, readings: READINGS,
                                         overlay: OVERLAY).run("|IGI.DIB|")
      didactic = result.card.didactic
      refute_nil didactic, "|IGI.DIB| is U3's osl_name — the overlay must join the card's OSL name"
      assert_equal "U3", didactic["name"]
      assert_equal "and", didactic["keyword"]
      assert_equal "C103", didactic["course"]
      assert_equal "unclear", didactic["certainty"], "the never-present-as-fact grade rides the panel"
      assert_includes didactic["attribution"], "Edubba"
    end

    # -- the OSL 00etc concordances (precompiled — Store::SignConcordances) --

    def concordance_catalog
      db = store_test_db
      Dir.mktmpdir do |dir|
        osl = File.join(dir, "osl")
        FileUtils.mkdir_p(File.join(osl, "00lib"))
        FileUtils.cp(File.join(Nabu::TestSupport.fixtures("osl"), "osl.asl"), File.join(osl, "00lib"))
        FileUtils.cp_r(File.join(Nabu::TestSupport.fixtures("osl"), "00etc"), osl)
        Nabu::Store::SignConcordances.rebuild!(catalog: db, canonical_dir: dir)
      end
      db
    end

    def test_the_card_carries_the_precompiled_concordances
      db = concordance_catalog
      card = Nabu::Query::SignCard.new(sign_list: SIGN_LIST, readings: READINGS, catalog: db).run("ŠEŠ").card
      conc = card.concordances
      assert_equal %w[Labat AKS ATU1 PGSL], conc.lists.keys.first(4), "the headline lists lead"
      assert_equal ["331"], conc.lists["Labat"]
      assert_equal ["182"], conc.lists["AKS"], "two assets agreeing fold to one number"
      assert_equal ["246"], conc.lists["ATU1"]
      assert_equal ["007"], conc.lists["PGSL"]
      assert_equal [%w[535 029,032]], conc.mzl_kwu
      assert_equal ["ŠEŠ"], conc.ebl
      assert_equal %w[Q87556389 Q87556614], conc.wikidata
      assert_equal [%w[ses šeš]], conc.value_maps["attinger"]
      assert_equal [%w[šeš še₁₆], %w[šes še₁₆]].sort, conc.value_maps["csf"].sort

      payload = Nabu::Query::SignCard.json_payload(
        Nabu::Query::SignCard.new(sign_list: SIGN_LIST, readings: READINGS, catalog: db).run("𒋀")
      )
      block = payload["card"]["concordances"]
      assert_equal ["331"], block["lists"]["Labat"]
      assert_equal [{ "mzl" => "535", "kwu" => "029,032" }], block["mzl_kwu"]
      assert_equal [{ "from" => "ses", "to" => "šeš" }], block["value_maps"]["attinger"]
      assert_equal ["535"], payload["card"]["lists"]["MZL"], "the existing keys are untouched (additive)"
    ensure
      db&.disconnect
    end

    def test_an_unnumbered_kwu_side_stays_null
      db = concordance_catalog
      card = Nabu::Query::SignCard.new(sign_list: SIGN_LIST, catalog: db).run("MIN").card
      assert_equal [["825", nil]], card.concordances.mzl_kwu
    ensure
      db&.disconnect
    end

    def test_no_catalog_or_no_rows_means_an_absent_concordance_block
      assert_nil card_for("ŠEŠ").card.concordances, "no catalog → absent block"
      assert_nil Nabu::Query::SignCard.json_payload(card_for("ŠEŠ"))["card"]["concordances"]
      db = concordance_catalog
      bare = Nabu::Query::SignCard.new(sign_list: SIGN_LIST, catalog: db).run("|A×AN|").card
      assert_nil bare.concordances, "a sign no asset joins → absent block, never an empty frame"
    ensure
      db&.disconnect
    end

    def test_no_overlay_or_no_entry_is_an_absent_panel_never_a_placeholder
      assert_nil card_for("ŠEŠ").card.didactic, "no overlay wired → absent section"
      with_overlay = Nabu::Query::SignCard.new(sign_list: SIGN_LIST, readings: READINGS,
                                               overlay: OVERLAY).run("ŠEŠ")
      assert_nil with_overlay.card.didactic, "overlay wired but no entry for this sign → absent"
    end
  end
end
