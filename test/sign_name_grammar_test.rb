# frozen_string_literal: true

require "test_helper"

# Nabu::SignNameGrammar: the per-block grammar that reads a sign's number,
# sound value or traditional name back out of its Unicode character name
# and the code charts' aliases. The names below are copied verbatim from
# UnicodeData.txt / NamesList.txt (Unicode 17.0); the expected readings are
# the standard ones of the field (Bennett's Linear B numbers, Laroche's
# Hieroglyphic Luwian list, the rune names of the Unicode Standard's Runic
# section, the Old Turkic letter names of its Old Turkic section).
class SignNameGrammarTest < Minitest::Test
  G = Nabu::SignNameGrammar

  def read(name, aliases: [])
    G.fields(name, aliases: aliases).to_h { |field| [field.label, field.value] }
  end

  def test_linear_b_syllabogram_gives_its_bennett_number_and_value
    assert_equal({ "Bennett number" => "B008", "sign class" => "syllabogram", "sound value" => "a" },
                 read("LINEAR B SYLLABLE B008 A"))
    assert_equal "nwa", read("LINEAR B SYLLABLE B048 NWA")["sound value"]
    assert_equal "syllabogram without an agreed value", read("LINEAR B SYMBOL B018")["sign class"]
    refute read("LINEAR B SYMBOL B018").key?("sound value")
  end

  def test_linear_b_ideograms_and_monograms_give_their_sense
    assert_equal "man", read("LINEAR B IDEOGRAM B100 MAN")["sense"]
    assert_equal "wheeled chariot", read("LINEAR B IDEOGRAM B240 WHEELED CHARIOT")["sense"]
    assert_equal({ "Bennett number" => "B211", "sign class" => "ideogram", "sense" => "vessel" },
                 read("LINEAR B IDEOGRAM VESSEL B211"))
    assert_equal "kapo", read("LINEAR B MONOGRAM B127 KAPO")["monogram of"]
  end

  def test_linear_a_gives_the_gorila_number_and_the_linear_b_homomorph
    assert_equal({ "GORILA number" => "AB001", "shared with Linear B as" => "B001" }, read("LINEAR A SIGN AB001"))
    assert_equal({ "GORILA number" => "A411-VAS" }, read("LINEAR A SIGN A411-VAS"))
    assert_equal({ "GORILA number" => "A709-2", "fraction sign" => "L2" }, read("LINEAR A SIGN A709-2 L2"))
  end

  def test_letter_names_of_the_alphabets
    assert_equal({ "letter name" => "alpa" }, read("UGARITIC LETTER ALPA"))
    assert_equal({ "letter name" => "ahsa" }, read("GOTHIC LETTER AHSA"))
    assert_equal({ "letter name" => "alf" }, read("PHOENICIAN LETTER ALF"))
    assert_equal({ "letter name" => "beith" }, read("OGHAM LETTER BEITH"))
    assert_equal({ "letter name" => "azu" }, read("GLAGOLITIC SMALL LETTER AZU"))
    assert_equal({ "letter name" => "an" }, read("GEORGIAN MTAVRULI CAPITAL LETTER AN"))
    assert_equal({ "letter name" => "mem", "form" => "final" }, read("HEBREW LETTER FINAL MEM"))
  end

  def test_unclear_shapes_give_nothing_rather_than_a_guess
    assert_empty read("GOTHIC LETTER NINETY"), "a numeral letter has no letter name in its name"
    assert_empty read("HEBREW LETTER ALEF WITH PATAH")
    assert_empty read("LATIN SMALL LETTER A")
    assert_empty read("CARIAN LETTER UUUU")
  end

  def test_runic_names_by_tradition_and_the_sound_value
    assert_equal({ "rune names" => "fehu · feoh · fe", "sound value" => "f" }, read("RUNIC LETTER FEHU FEOH FE F"))
    assert_equal({ "rune names" => "thurisaz · thurs · thorn" }, read("RUNIC LETTER THURISAZ THURS THORN"))
    assert_equal({ "rune names" => "os", "sound value" => "o" }, read("RUNIC LETTER OS O"))
    assert_equal({ "form" => "long-branch", "rune names" => "hagall", "sound value" => "h" },
                 read("RUNIC LETTER LONG-BRANCH-HAGALL H"))
    assert_equal({ "form" => "dotted", "sound value" => "n" }, read("RUNIC LETTER DOTTED-N"))
    assert_equal({ "sound value" => "v" }, read("RUNIC LETTER V"))
  end

  def test_old_turkic_variety_consonant_and_vowel_class
    assert_equal({ "variety" => "Orkhon", "consonant" => "b", "vowel class" => "front (ä, e)" },
                 read("OLD TURKIC LETTER ORKHON AEB"))
    assert_equal({ "variety" => "Yenisei", "consonant" => "b", "vowel class" => "back (a, ı)" },
                 read("OLD TURKIC LETTER YENISEI AB"))
    assert_equal "rounded front (ö, ü)", read("OLD TURKIC LETTER ORKHON OEK")["vowel class"]
    assert_equal "either (front or back)", read("OLD TURKIC LETTER ORKHON EZ")["vowel class"]
    assert_equal({ "variety" => "Orkhon", "vowel" => "a" }, read("OLD TURKIC LETTER ORKHON A"))
  end

  def test_anatolian_hieroglyphs_give_laroche_numbers_and_logogram_names_from_the_charts
    fields = G.fields("ANATOLIAN HIEROGLYPH A001", aliases: ["ego"])
    assert_equal([["Laroche number", "L. 1", G::NAME], ["logogram name", "EGO", G::CHARTS]],
                 fields.map { |field| [field.label, field.value, field.source] })
    assert_equal "L. 10a", read("ANATOLIAN HIEROGLYPH A010A")["Laroche number"]
    assert_equal "mu", read("ANATOLIAN HIEROGLYPH A107A", aliases: ["syllabic mu"])["syllabic value"]
    assert_equal "ra or ri", read("ANATOLIAN HIEROGLYPH A383 RA OR RI")["sound value"]
  end

  def test_old_hungarian_letter_names_and_values_from_the_charts
    fields = G.fields("OLD HUNGARIAN CAPITAL LETTER ECS", aliases: ["Cs"])
    assert_equal([["letter name", "ecs", G::NAME], ["sound value", "cs", G::CHARTS]],
                 fields.map { |field| [field.label, field.value, field.source] })
    assert_equal({ "letter name" => "a", "sound value" => "a" }, read("OLD HUNGARIAN CAPITAL LETTER A"))
    assert_equal({ "letter name" => "amb" }, read("OLD HUNGARIAN CAPITAL LETTER AMB"))
  end

  def test_syllabaries_and_value_scripts
    assert_equal({ "sound value" => "ka" }, read("CYPRIOT SYLLABLE KA"))
    assert_equal({ "sound value" => "tha" }, read("OLD PERSIAN SIGN THA"))
    assert_equal({ "logogram" => "xshaayathiya" }, read("OLD PERSIAN SIGN XSHAAYATHIYA"))
    assert_equal({ "Cypro-Minoan sign number" => "CM001" }, read("CYPRO-MINOAN SIGN CM001"))
    assert_equal({ "sound value" => "ka" }, read("BRAHMI LETTER KA"))
    assert_equal({ "transliteration" => "bh" }, read("LYCIAN LETTER BH"))
  end
end
