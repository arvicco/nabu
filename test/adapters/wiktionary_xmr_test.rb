# frozen_string_literal: true

require "test_helper"

# Wiktionary-Meroitic: the lang_code "xmr" split of kaikki's wiktextract
# extraction on the shared WiktionaryKaikki base. Trimmed-real fixture: 2
# raw-dump records (bk · 𐦨𐦡𐦷𐦡𐦥𐦢), selected by rule (README). Stored code xmr.
class WiktionaryXmrTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryXmr
  def kaikki_slug = "wiktionary-xmr"
  def kaikki_filename = "kaikki.org-dictionary-Meroitic.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Meroitic/"
  def kaikki_language = "xmr"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "bk:name" }
    assert_equal "a male given name", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "egy" && r.relation == "derived" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "𐦨𐦡𐦷𐦡𐦥𐦢:name" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "cop" && r.word == "ⲡⲉⲣⲟⲩⲉ" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-xmr"]
    assert_equal Nabu::Adapters::WiktionaryXmr, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "xmr"
  end
end
