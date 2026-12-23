# frozen_string_literal: true

require "test_helper"

# Wiktionary-test_the_second_entry_reads_with_its_gloss: the lang_code "ket"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (а · е), selected by rule (README).
# Stored code ket.
class WiktionaryKetTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryKet
  def kaikki_slug = "wiktionary-ket"
  def kaikki_filename = "kaikki.org-dictionary-Ket.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Ket/"
  def kaikki_language = "ket"
  def kaikki_entry_count = 2

  def test_the_first_entry_reads_with_its_gloss
    entry = kaikki_document.entries.find { |e| e.entry_id == "а:character" }
    assert_equal "A letter of the Ket alphabet, written in the Cyrillic script.", entry.gloss
    assert_equal "ket", entry.language
  end

  def test_the_second_entry_reads_with_its_gloss
    entry = kaikki_document.entries.find { |e| e.entry_id == "е:noun" }
    assert_equal "iron (metal)", entry.gloss
    assert_equal "ket", entry.language
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-ket"]
    assert_equal Nabu::Adapters::WiktionaryKet, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-23"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "ket"
  end
end
