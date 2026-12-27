# frozen_string_literal: true

require "test_helper"

# Query::UnicodeCard — the generic sign card every encoded character gets
# from the Unicode Character Database: identity, category in words, case
# and letter-form relations, the code charts' notes, the right-to-left
# class where it matters, and the held passages that carry the sign. Its
# entry points are the glyph, the code point and the Unicode name. Built
# on the trimmed real UCD fixture (test/fixtures/ucd/, Unicode 17.0.0).
module Query
  class UnicodeCardTest < Minitest::Test
    FIXTURE = File.expand_path("../fixtures/ucd/UnicodeData.txt", __dir__)

    def setup
      @ucd = Nabu::Ucd.load(FIXTURE)
    end

    def lens(fulltext: nil, languages: nil)
      Nabu::Query::UnicodeCard.new(ucd: @ucd, fulltext: fulltext, languages: languages)
    end

    # -- identity -------------------------------------------------------------

    def test_a_phoenician_letter_gets_a_full_identity_card
      card = lens.run("𐤀").card
      identity = card.identity
      assert_equal "U+10900", identity.codepoint
      assert_equal "PHOENICIAN LETTER ALF", identity.name
      assert_equal "Other Letter", identity.category
      assert_equal "Phoenician", identity.script
      assert_equal "Phnx", identity.script_code
      assert_equal "Phoenician (U+10900–U+1091F)", identity.block
      assert_equal "5.0", identity.age
      assert_equal([["U+05D0", "א"]], identity.see_also.map { |ref| [ref.codepoint, ref.glyph] })
    end

    def test_a_right_to_left_letter_states_its_direction_and_a_left_to_right_one_does_not
      assert_equal "R", lens.run("𐤀").card.bidi.fetch(:class)
      assert_match(/right to left/, lens.run("𐤀").card.bidi.fetch(:label))
      assert_nil lens.run("ა").card.bidi, "left to right is the default and goes unsaid"
    end

    def test_script_extensions_are_named
      card = lens.run("჻").card
      assert_equal "Common", card.identity.script
      assert_equal %w[Georgian Glagolitic Latin], card.script_extensions
    end

    # -- relations --------------------------------------------------------------

    def test_georgian_an_is_related_to_its_case_pair_and_its_other_forms
      related = lens.run("ა").card.related.to_h { |row| [row.codepoint, row.relation] }
      assert_equal "uppercase", related.fetch("U+1C90")
      assert_equal "same letter", related.fetch("U+10A0")
      assert_equal "same letter", related.fetch("U+2D00")
      refute related.key?("U+10D0"), "a sign is not related to itself"
    end

    def test_asomtavruli_an_has_its_nuskhuri_lowercase
      related = lens.run("Ⴀ").card.related
      lower = related.find { |row| row.relation == "lowercase" }
      assert_equal "ⴀ", lower.glyph
      assert_equal "GEORGIAN SMALL LETTER AN", lower.name
    end

    def test_glagolitic_azu_has_its_lowercase
      related = lens.run("Ⰰ").card.related
      assert_equal([%w[lowercase ⰰ]], related.map { |row| [row.relation, row.glyph] })
    end

    def test_a_sign_with_no_relation_has_an_empty_list
      assert_empty lens.run("𐎠").card.related
    end

    # -- entry points -------------------------------------------------------------

    def test_a_code_point_reaches_the_card
      %w[U+10900 u+10900 0x10900].each do |input|
        result = lens.run(input)
        assert_equal "PHOENICIAN LETTER ALF", result.card&.identity&.name, input
      end
    end

    def test_the_full_unicode_name_reaches_the_card_in_any_case
      assert_equal "U+10900", lens.run("PHOENICIAN LETTER ALF").card.identity.codepoint
      assert_equal "U+10900", lens.run("phoenician letter alf").card.identity.codepoint
    end

    def test_a_derived_ideograph_name_reaches_the_card
      assert_equal "U+6C34", lens.run("CJK UNIFIED IDEOGRAPH-6C34").card.identity.codepoint
    end

    def test_one_word_of_a_name_that_names_one_sign_reaches_its_card
      card = lens.run("fehu").card
      assert_equal "RUNIC LETTER FEHU FEOH FE F", card.identity.name
    end

    def test_a_chart_alias_reaches_the_card
      assert_equal "HEBREW LETTER ALEF", lens.run("aleph").card.identity.name
    end

    def test_words_that_name_several_signs_list_them
      result = lens.run("georgian an")
      assert_nil result.card
      assert_equal %w[U+10A0 U+10D0 U+1C90 U+2D00], result.matches.map(&:codepoint)
      assert_equal 4, result.total
      assert_equal "Ⴀ", result.matches.first.glyph
    end

    def test_a_mistyped_name_answers_the_nearest_names
      result = lens.run("PHOENICIAN LETTER ALEF")
      assert_nil result.card
      assert_empty result.matches
      assert_equal "PHOENICIAN LETTER ALF", result.nearest.first.name
      assert_equal "𐤀", result.nearest.first.glyph
    end

    def test_nothing_near_answers_an_empty_result
      result = lens.run("ZZZQQQ XXYYZZ")
      assert_nil result.card
      assert_empty result.matches
      assert_empty result.nearest
    end

    def test_an_unassigned_code_point_is_no_card
      assert_nil lens.run("U+10FFFF").card
    end

    def test_the_input_shape_test_is_cheap_and_honest
      assert Nabu::Query::UnicodeCard.codepoint_input?("U+10900")
      refute Nabu::Query::UnicodeCard.codepoint_input?("MZL535")
      refute Nabu::Query::UnicodeCard.codepoint_input?("852"), "a bare number is a sign-list number"
    end

    # -- attestation --------------------------------------------------------------

    def test_attestation_counts_the_held_passages_by_language_with_names
      fulltext = postings_db([[1, "ა", "oge", 30], [2, "ა", "oge", 5], [3, "ა", "kat", 7]])
      languages = Struct.new(:names) { def name(code) = names[code] }
                        .new({ "oge" => "Old Georgian", "kat" => "Georgian" })
      attestation = lens(fulltext: fulltext, languages: languages).run("ა").card.attestation
      assert_equal 42, attestation.passages
      assert_equal([["oge", "Old Georgian", 35], ["kat", "Georgian", 7]],
                   attestation.languages.map { |row| [row.code, row.name, row.passages] })
    ensure
      fulltext&.disconnect
    end

    def test_a_current_index_without_the_sign_is_a_real_zero
      fulltext = postings_db([[1, "ა", "oge", 3]])
      attestation = lens(fulltext: fulltext).run("𐎠").card.attestation
      assert_equal 0, attestation.passages
      assert_empty attestation.languages
    ensure
      fulltext&.disconnect
    end

    def test_no_index_means_no_attestation_line
      assert_nil lens.run("𐎠").card.attestation
    end

    # -- the machine shape ----------------------------------------------------------

    def test_the_payload_is_the_card_under_kind_unicode
      payload = Nabu::Query::UnicodeCard.json_payload(lens.run("𐤀"))
      assert_equal "unicode", payload.fetch("kind")
      assert_nil payload.fetch("card"), "card stays the rich systems' key"
      unicode = payload.fetch("unicode")
      assert_equal "PHOENICIAN LETTER ALF", unicode.dig("identity", "name")
      assert_equal "R", unicode.dig("bidi", "class")
      assert_equal [], unicode.fetch("related")
    end

    def test_the_payload_of_a_name_list_carries_the_matches
      payload = Nabu::Query::UnicodeCard.json_payload(lens.run("georgian an"))
      assert_nil payload["unicode"]
      assert_equal 4, payload.fetch("matches").size
      assert_equal({ "codepoint" => "U+10A0", "glyph" => "Ⴀ", "name" => "GEORGIAN CAPITAL LETTER AN",
                     "script" => "Georgian" }, payload.fetch("matches").first)
    end

    # -- the lens in the sign lookup ---------------------------------------------

    def lookup = Nabu::Query::SignLookup.new(Nabu::Query::SignLookup::Sources.new(ucd: @ucd))

    def test_the_lens_is_registered_in_the_sign_lookup
      assert_includes Nabu::Query::SignLookup::LENSES, Nabu::Query::UnicodeLens
      assert_equal "unicode-name", Nabu::Query::SignLookup.qualifier("unicode")
    end

    # A single Basic Latin letter or digit is what a reader types as the
    # start of a reading or a name, not a sign asked about: "any" leaves
    # it to the other lenses, the Unicode qualifier and the code point
    # still give its card.
    def test_any_leaves_a_single_latin_letter_or_digit_alone
      assert_empty lookup.run("a").groups
      assert_empty lookup.run("0").groups
      assert_equal "LATIN SMALL LETTER A", one_group("a", as: "unicode-name").payload.dig("unicode", "identity", "name")
      assert_equal "LATIN SMALL LETTER A", one_group("U+0061").payload.dig("unicode", "identity", "name")
      assert_equal "GREEK SMALL LETTER ALPHA", one_group("α").payload.dig("unicode", "identity", "name")
    end

    def test_the_latin_hint_names_the_choice_that_gives_the_card
      assert Nabu::Query::UnicodeLens.latin_start?("v")
      refute Nabu::Query::UnicodeLens.latin_start?("α")
      refute Nabu::Query::UnicodeLens.latin_start?("va")
      hint = Nabu::Query::UnicodeLens.latin_hint("v", choice: "the choice X")
      assert_match(/"v" is also the Latin letter v/, hint)
      assert_match(/the choice X/, hint)
      assert_match(/the digit 7/, Nabu::Query::UnicodeLens.latin_hint("7", choice: "X"))
    end

    def test_any_reads_a_glyph_no_richer_lens_holds_and_a_code_point
      group = one_group("𐤀")
      assert_equal %w[unicode unicode-name], [group.lens, group.as]
      assert_equal "U+10900", one_group("U+10900").payload.dig("unicode", "identity", "codepoint")
      assert_equal 1, lookup.run("PHOENICIAN LETTER ALF").groups.size, "a whole name answers in every lens"
    end

    def test_any_leaves_a_name_word_and_a_han_glyph_to_others
      assert_empty lookup.run("fehu").groups, "a word of a name is the unicode-name lens's"
      assert_empty lookup.run("georgian an").groups
      assert_empty lookup.run("水").groups, "Han has its own card"
      assert_equal "RUNIC LETTER FEHU FEOH FE F",
                   one_group("fehu", as: "unicode-name").payload.dig("unicode", "identity", "name")
      assert_equal 4, one_group("georgian an", as: "unicode-name").count
    end

    def test_the_command_line_lines_come_from_the_lens
      lines = Nabu::Query::UnicodeLens.text_lines(one_group("ა"))
      assert_includes lines, "GEORGIAN LETTER AN — Lowercase Letter"
      assert_includes lines, "related: Ა U+1C90 (uppercase) · Ⴀ U+10A0 (same letter) · ⴀ U+2D00 (same letter)"
    end

    private

    def one_group(input, **)
      groups = lookup.run(input, **).groups
      assert_equal 1, groups.size, groups.map(&:lens).inspect
      groups.first
    end

    def postings_db(rows)
      fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      Nabu::Store::Indexer.create_char_postings_table(fulltext)
      chars = rows.to_h { |(source, char, language, docs)| [[source, char, language], docs] }
      Nabu::Store::Indexer.write_char_postings(fulltext, chars, stamp_class: true)
      fulltext
    end
  end
end
