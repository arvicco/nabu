# frozen_string_literal: true

require "test_helper"

# Wiktionary-Carian: the lang_code "xcr" split of kaikki's wiktextract
# extraction on the shared WiktionaryKaikki base. Trimmed-real fixture: 2
# raw-dump records (𐊠 · 𐊲𐊼), selected by rule (README). Stored code xcr.
class WiktionaryXcrTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryXcr
  def kaikki_slug = "wiktionary-xcr"
  def kaikki_filename = "kaikki.org-dictionary-Carian.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Carian/"
  def kaikki_language = "xcr"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "𐊲𐊼:pron" }
    assert_equal "I", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "ine-ana-pro" && r.relation == "inherited" })
  end

  def test_a_second_entry_reads_with_its_gloss
    entry = kaikki_document.entries.find { |e| e.entry_id == "𐊠:character" }
    assert_equal "A letter of the Carian alphabet.", entry.gloss
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-xcr"]
    assert_equal Nabu::Adapters::WiktionaryXcr, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "xcr"
  end
end
