# frozen_string_literal: true

require "test_helper"

# Wiktionary-Minaean: the lang_code "inm" split of kaikki's wiktextract
# extraction on the shared WiktionaryKaikki base. Trimmed-real fixture: 2
# raw-dump records (𐩣𐩲𐩹𐩧 · 𐩨𐩬), selected by rule (README). Stored code inm.
class WiktionaryInmTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryInm
  def kaikki_slug = "wiktionary-inm"
  def kaikki_filename = "kaikki.org-dictionary-Minaean.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Minaean/"
  def kaikki_language = "inm"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "𐩨𐩬:noun:1" }
    assert_equal "son", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "sem-pro" && r.relation == "inherited" })
  end

  def test_a_second_entry_reads_with_its_gloss
    entry = kaikki_document.entries.find { |e| e.entry_id == "𐩣𐩲𐩹𐩧:noun" }
    assert_equal "counterscarp", entry.gloss
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-inm"]
    assert_equal Nabu::Adapters::WiktionaryInm, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "inm"
  end
end
