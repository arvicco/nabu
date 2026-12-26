# frozen_string_literal: true

require "test_helper"

# Wiktionary-Tangut: the lang_code "txg" split of kaikki's wiktextract
# extraction on the shared WiktionaryKaikki base. Trimmed-real fixture: 2
# raw-dump records (𗋽 · 𗀋), selected by rule (README). Stored code txg.
class WiktionaryTxgTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryTxg
  def kaikki_slug = "wiktionary-txg"
  def kaikki_filename = "kaikki.org-dictionary-Tangut.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Tangut/"
  def kaikki_language = "txg"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "𗀋:character" }
    assert_equal "snake", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "sit-pro" && r.relation == "inherited" })
  end

  def test_a_second_entry_reads_with_its_gloss
    entry = kaikki_document.entries.find { |e| e.entry_id == "𗋽:character" }
    assert_equal "water", entry.gloss
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-txg"]
    assert_equal Nabu::Adapters::WiktionaryTxg, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "txg"
  end
end
