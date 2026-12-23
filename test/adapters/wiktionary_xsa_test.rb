# frozen_string_literal: true

require "test_helper"

# Wiktionary-test_a_descendant_tree_mints_its_reflex: the lang_code "xsa" split
# of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (𐩱𐩡 · 𐩷𐩺𐩨), selected by rule
# (README). Stored code xsa.
class WiktionaryXsaTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryXsa
  def kaikki_slug = "wiktionary-xsa"
  def kaikki_filename = "kaikki.org-dictionary-Sabaean.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Sabaean/"
  def kaikki_language = "xsa"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "𐩱𐩡:noun:3" }
    assert_equal "Source-listed singular form of 𐩱𐩡𐩣 (ʾlm, “god; deity”), especially in construct and " \
                 "pronominal-suffix contexts.", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "sem-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "𐩷𐩺𐩨:noun" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "ayn" && r.word == "طيب" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-xsa"]
    assert_equal Nabu::Adapters::WiktionaryXsa, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-23"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "xsa"
  end
end
