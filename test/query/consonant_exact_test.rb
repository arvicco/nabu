# frozen_string_literal: true

require "test_helper"

module Query
  # Nabu::Query::ConsonantExact — in the consonantal transliteration of
  # Ugaritic the marks are consonants (ḫ ≠ ḥ ≠ h, ṯ ≠ t). Lines are CUC's
  # own (tf/0.4.0): KTU 1.179 I.35, 1.2 IV.21, 1.6 III.10, 1.105 I.12,
  # 1.100 I.73.
  class ConsonantExactTest < Minitest::Test
    DREAM = "xxxnh . w ḫlm aṯt . iṯt . k yṯnyn . bn . ʿnm"
    STRIKE = "bd bʿl . km . nšr b uṣbʿth . hlm . qdq"
    HLM = "b ḥlm . lṭpn . il d pid"
    TWO = "l kṯr . ṯn šm ʿlm"
    TN = "tn . nḥšm . y ḥr . tn . km"

    # Each line its own urn (a row is judged once per urn).
    def row(text, language: "uga", urn: "urn:nabu:cuc:#{text.hash}") = { text: text, language: language, urn: urn }

    def test_a_ugaritic_line_stands_only_with_the_consonants_as_typed
      filter = Nabu::Query::ConsonantExact.for("ḫlm")
      assert filter.keep?(row(DREAM))
      refute filter.keep?(row(STRIKE))
      refute filter.keep?(row(HLM))
      assert_equal 2, filter.set_aside
      assert_equal({ "hlm" => 1, "ḥlm" => 1 }, filter.forms)
      assert_match(/2 passages .*\(hlm 1, ḥlm 1\) set aside — --fold includes them/, filter.note)
    end

    # The corpus prints restored signs in [ ] inside a word (KTU 1.16 II 46,
    # KTU 1.14 II 19): the word is read across the bracket, as the index
    # joins it.
    def test_a_word_is_read_across_a_restoration_bracket
      restored_l = "qdš . nny . ḥ[l]m . adr"
      restored_h = "yn . b gl .  [ḫ]rṣ . nbt"
      dream = Nabu::Query::ConsonantExact.for("ḫlm")
      refute dream.keep?(row(restored_l)), "ḥ[l]m is ḥlm, not ḫlm"
      assert_equal({ "ḥlm" => 1 }, dream.forms)
      assert Nabu::Query::ConsonantExact.for("ḥlm").keep?(row(restored_l))
      assert Nabu::Query::ConsonantExact.for("ḫrṣ").keep?(row(restored_h)), "[ḫ]rṣ is ḫrṣ"
      refute Nabu::Query::ConsonantExact.for("ḥrṣ").keep?(row(restored_h))
    end

    def test_a_plain_letter_is_a_consonant_too
      filter = Nabu::Query::ConsonantExact.for("tn")
      assert filter.keep?(row(TN))
      refute filter.keep?(row(TWO)), "ṯn is not tn"
    end

    def test_other_languages_and_bridged_hits_are_never_judged
      filter = Nabu::Query::ConsonantExact.for("ḫlm")
      assert filter.keep?(row(STRIKE, language: "grc", urn: "urn:cts:greekLit:x:1")), "the fold stands elsewhere"
      assert filter.keep?(row("ktu", language: "uga")), "not found even folded: a bridge matched it"
      assert filter.keep?(row(STRIKE, language: "und", urn: "urn:nabu:cuc:ktu-1.2:IV.21")) == false,
             "the CUC's undetermined lines are the same transliteration"
      assert_equal 1, filter.set_aside
    end

    def test_a_prefix_and_a_phrase_are_judged_word_by_word
      prefix = Nabu::Query::ConsonantExact.for("ḫl*")
      assert prefix.keep?(row(DREAM))
      refute prefix.keep?(row(STRIKE))
      phrase = Nabu::Query::ConsonantExact.for('"b ḥlm"')
      assert phrase.keep?(row(HLM))
      refute phrase.keep?(row("b hlm"))
    end

    def test_only_a_latin_query_arms_it_and_the_scope_is_named
      assert_nil Nabu::Query::ConsonantExact.for("μῆνιν")
      assert Nabu::Query::ConsonantExact.scope?(lang: "uga", source: nil, sources: nil)
      assert Nabu::Query::ConsonantExact.scope?(lang: nil, source: "cuc", sources: nil)
      refute Nabu::Query::ConsonantExact.scope?(lang: "grc", source: nil, sources: nil)
      refute Nabu::Query::ConsonantExact.scope?(lang: nil, source: nil, sources: %w[cuc perseus])
    end
  end
end
