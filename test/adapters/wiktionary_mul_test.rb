# frozen_string_literal: true

require "test_helper"

# Wiktionary-Translingual: the lang_code "mul" split of kaikki's wiktextract
# extraction, kept to its CHARACTER entries (the sign entries: letter
# names, values and descent) on the shared WiktionaryKaikki base. The
# split's other records (taxonomic names, symbols, abbreviations) are a
# rejected grain, counted as skipped by rule. Trimmed-real fixture: 6
# raw-dump records in dump order (README) — 4 character entries (国 · ᚁ ·
# ᚠ · 𐌅) and one specimen of each rejected grain (A, a name; X, a symbol).
class WiktionaryMulTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryMul
  def kaikki_slug = "wiktionary-mul"
  def kaikki_filename = "kaikki.org-dictionary-Translingual.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Translingual/"
  def kaikki_language = "mul"
  def kaikki_entry_count = 4

  def test_only_the_character_entries_are_minted
    assert_equal %w[国:character ᚁ:character ᚠ:character 𐌅:character], kaikki_document.map(&:entry_id)
  end

  def test_the_other_grains_are_skipped_by_rule_and_counted
    skips = kaikki_adapter_class.new.discovery_skips(kaikki_fixtures)
    assert_equal 2, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
    assert_equal 1, skips.notes.size
    assert_match(/2 Translingual records that are not character entries/, skips.notes.first)
  end

  def test_a_rune_carries_its_name_value_and_descent
    entry = kaikki_entry("ᚠ")
    annotations = entry.annotations
    assert_equal ["*fehu (“cattle”)"], annotations.fetch("letter_name")
    assert_equal ["/ɸ/ or /f/"], annotations.fetch("letter_value")
    assert_match(/\AProbably from the Etruscan 𐌅 \(v\), from the Phoenician character waw/,
                 annotations.fetch("descent").first)
    assert_match(/reconstructed name \*fehu/, entry.gloss)
  end

  def test_an_ogham_letter_carries_its_latin_value_and_no_invented_descent
    annotations = kaikki_entry("ᚁ").annotations
    assert_equal ["Latin letter B"], annotations.fetch("letter_value")
    refute annotations.key?("descent"), "no etymology upstream — none invented"
    refute annotations.key?("letter_name"), "the gloss names no letter name"
  end

  def test_an_old_italic_letter_carries_its_letter_name_and_transliteration
    annotations = kaikki_entry("𐌅").annotations
    assert_equal ["ve"], annotations.fetch("letter_name")
    assert_includes annotations.fetch("letter_value"), "⟨f⟩ or ⟨v⟩"
  end

  def test_a_han_entry_carries_no_spurious_romanization
    annotations = kaikki_entry("国").annotations
    refute annotations.key?("romanization"), "the Han head's source tags (GJKV) are no romanization"
  end

  def test_the_registry_row_reads_the_wiktextract_split
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-mul"]
    assert_equal Nabu::Adapters::WiktionaryMul, entry.adapter_class
    refute entry.wired, "unwired until the first sync is verified"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "mul"
  end
end
