# frozen_string_literal: true

require "test_helper"

# Wiktionary-test_the_second_entry_reads_with_its_gloss: the lang_code "myv"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (б · чай), selected by rule (README).
# Stored code myv.
class WiktionaryMyvTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryMyv
  def kaikki_slug = "wiktionary-myv"
  def kaikki_filename = "kaikki.org-dictionary-Erzya.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Erzya/"
  def kaikki_language = "myv"
  def kaikki_entry_count = 2

  def test_the_first_entry_reads_with_its_gloss
    entry = kaikki_document.entries.find { |e| e.entry_id == "б:character" }
    assert_equal "The second letter of the Erzya alphabet, written in the Cyrillic script.", entry.gloss
    assert_equal "myv", entry.language
  end

  def test_the_second_entry_reads_with_its_gloss
    entry = kaikki_document.entries.find { |e| e.entry_id == "чай:noun" }
    assert_equal "tea", entry.gloss
    assert_equal "myv", entry.language
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-myv"]
    assert_equal Nabu::Adapters::WiktionaryMyv, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-23"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "myv"
  end
end
