# frozen_string_literal: true

require "test_helper"

# Wiktionary-Venetic: the lang_code "xve" split of kaikki's wiktextract
# extraction on the shared WiktionaryKaikki base. Trimmed-real fixture: 2
# raw-dump records (𐌌𐌄𐌙𐌏 · 𐌅𐌇𐌏𐌖𐌙𐌏𐌍𐌕𐌀), selected by rule (README). Stored code xve.
class WiktionaryXveTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryXve
  def kaikki_slug = "wiktionary-xve"
  def kaikki_filename = "kaikki.org-dictionary-Venetic.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Venetic/"
  def kaikki_language = "xve"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "𐌌𐌄𐌙𐌏:pron" }
    assert_equal "me (inflection of 𐌄𐌙𐌏 (ego, “I”))", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "ine-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "𐌅𐌇𐌏𐌖𐌙𐌏𐌍𐌕𐌀:name" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "la" && r.word == "Fougonta" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-xve"]
    assert_equal Nabu::Adapters::WiktionaryXve, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "xve"
  end
end
