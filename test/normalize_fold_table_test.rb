# frozen_string_literal: true

require "test_helper"

# Normalize.search_form reads its generic fold through a per-character table
# (Normalize.generic_fold). The index's form must not move by a byte: every
# text folds exactly as the whole-string fold did (the reference below is
# search_form as it was written before the table).
class NormalizeFoldTableTest < Minitest::Test
  N = Nabu::Normalize

  def reference(text, language)
    subtag = N.primary_subtag(language)
    src = N.nfc(text).downcase
    neutralizer = N::SCRIPT_NEUTRALIZATIONS[subtag]
    src = neutralizer.call(src).first if neutralizer
    folded = N.fold_diacritics(src)
    extra = N::LANGUAGE_FOLDS[subtag]
    extra ? extra.call(folded) : folded
  end

  SAMPLES = {
    "grc" => "Ἐν ἀρχῇ ἦν ὁ λόγος, καὶ ὁ λόγος ἦν πρὸς τὸν θεόν· ΛΟΓΟΣ ᾠδῇ (λ)όγος",
    "lat" => "Gallia est omnis diuisa in partes tres; Ivlivs IVSTVS uenit",
    "eng" => "In the Beginning was the Word — ſo ſaith the ÆTHELING",
    "akk" => "{d}UTU-ši a-na KUR.KUR₂ i-ṣa-bat ZIₓ ki/di",
    "lzh" => "學而時習之，不亦說乎 一明",
    "jpn" => "だからのである。カタカナ",
    "cop" => "ⲁⲛⲟⲕ⳿ ⲡⲉ ⲡⲛⲟⲩⲧⲉ",
    "ang" => "Hwæt! We Gardena in geardagum þeodcyninga þrym gefrunon",
    "hbo" => "בְּרֵאשִׁית בָּרָא אֱלֹהִים",
    "san" => "धर्मक्षेत्रे कुरुक्षेत्रे dharmakṣetre",
    "chu" => "Въ началѣ бѣ слово",
    "bod" => "བཀྲ་ཤིས་བདེ་ལེགས།",
    "deu" => "Straße İstanbul ǅ ﬁ",
    "ara" => "بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ",
    "osp" => "dame<n>te diole cinco sentidos assi como. ver. oyr.",
    "kor" => "ᄀ́ᅡ 가나다 q́",
    "eng-x" => "a^b-c\\d ^-\\ q́ ೋ [λ]ó(γ)ος"
  }.freeze

  def test_every_fold_family_folds_as_the_whole_string_did
    SAMPLES.each do |language, text|
      assert_equal reference(text, language), N.search_form(text, language: language), language
    end
    assert_equal reference("Ὁ ΛΌΓΟΣ", nil), N.search_form("Ὁ ΛΌΓΟΣ", language: nil)
  end

  # Past TRANSLATE_FROM the fold is written by delete and tr over the
  # distinct characters; a character that downcases to two (İ) sends the
  # text back to substitution. Both stay the reference fold.
  def test_a_book_length_passage_folds_as_the_whole_string_did
    SAMPLES.each do |language, text|
      long = ([text] * ((N::TRANSLATE_FROM / text.bytesize) + 2)).join(" ")
      assert_operator long.bytesize, :>=, N::TRANSLATE_FROM
      assert_equal reference(long, language), N.search_form(long, language: language), language
    end
  end

  # A mark between two jamo is stripped and the jamo then compose: the
  # per-character pieces are not NFC, and the whole-string fold is taken.
  def test_pieces_that_compose_across_a_boundary_take_the_whole_string_fold
    assert_equal "가", N.search_form("ᄀ́ᅡ", language: "kor")
  end

  def test_an_ascii_text_is_only_lowered
    assert_equal "gallia est omnis", N.search_form("Gallia EST omnis", language: "eng")
    assert_equal Encoding::UTF_8, N.search_form("Gallia", language: "eng").encoding
  end
end
