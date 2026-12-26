# frozen_string_literal: true

require "test_helper"

# Wiktionary-Iberian: the lang_code "xib" split of kaikki's wiktextract
# extraction on the shared WiktionaryKaikki base. Trimmed-real fixture: 2
# raw-dump records (on · ik), selected by rule (README). Stored code xib.
class WiktionaryXibTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryXib
  def kaikki_slug = "wiktionary-xib"
  def kaikki_filename = "kaikki.org-dictionary-Iberian.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Iberian/"
  def kaikki_language = "xib"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss
    entry = kaikki_document.entries.find { |e| e.entry_id == "on:adj" }
    assert_equal "good", entry.gloss
  end

  def test_a_second_entry_reads_with_its_gloss
    entry = kaikki_document.entries.find { |e| e.entry_id == "ik:pron" }
    assert_equal "my (firt person singular possessive)", entry.gloss
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-xib"]
    assert_equal Nabu::Adapters::WiktionaryXib, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "xib"
  end
end
