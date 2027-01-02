# frozen_string_literal: true

require "test_helper"

module Query
  # Nabu::Query::FoldMap is Normalize.fold_with_map read through a
  # per-character memo: the same folded string and the same map, for
  # every fold family, and fast on a book-length passage.
  class FoldMapTest < Minitest::Test
    SAMPLES = {
      "grc" => "Ἐν ἀρχῇ ἦν ὁ λόγος, καὶ ὁ λόγος ἦν πρὸς τὸν θεόν· ΛΟΓΟΣ ᾠδῇ (λ)όγος",
      "lat" => "Gallia est omnis diuisa in partes tres; Ivlivs IVSTVS uenit",
      "eng" => "In the Beginning was the Word — ſo ſaith the ÆTHELING",
      "akk" => "{d}UTU-ši a-na KUR.KUR₂ i-ṣa-bat ZIₓ",
      "lzh" => "學而時習之，不亦說乎 一明",
      "jpn" => "だからのである。カタカナ",
      "cop" => "ⲁⲛⲟⲕ⳿ ⲡⲉ ⲡⲛⲟⲩⲧⲉ",
      "ang" => "Hwæt! We Gardena in geardagum þeodcyninga þrym gefrunon",
      "hbo" => "בְּרֵאשִׁית בָּרָא אֱלֹהִים",
      "san" => "धर्मक्षेत्रे कुरुक्षेत्रे dharmakṣetre",
      "chu" => "Въ началѣ бѣ слово",
      "okm" => "國之語音이〮 나랏〮말〯ᄊᆞ미〮 異乎中國ᄒᆞ〮야〮",
      "deu" => "Straße İstanbul ǅ ﬁ",
      "eng-x" => "a^b-c\\d ^-\\ q́ ೋ [λ]ó(γ)ος"
    }.freeze

    def test_the_fold_and_the_map_are_normalizes_own
      SAMPLES.each do |language, text|
        assert_equal Nabu::Normalize.fold_with_map(text, language: language),
                     Nabu::Query::FoldMap.fold_with_map(text, language: language), language
      end
      assert_equal Nabu::Normalize.fold_with_map("Ὁ ΛΌΓΟΣ", language: nil),
                   Nabu::Query::FoldMap.fold_with_map("Ὁ ΛΌΓΟΣ", language: nil), "no language: the generic fold"
    end

    def test_a_book_length_passage_folds_in_one_cheap_pass
      text = "Ἐν ἀρχῇ ἦν ὁ λόγος, καὶ ὁ λόγος ἦν πρὸς τὸν θεόν. " * 12_000
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      folded, map = Nabu::Query::FoldMap.fold_with_map(text, language: "grc")
      elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
      assert_equal folded.length, map.length
      assert_equal Nabu::Normalize.search_form(text, language: "grc"), folded
      assert_operator elapsed, :<, 1.5, "600,000 characters, each distinct one folded once"
    end
  end
end
