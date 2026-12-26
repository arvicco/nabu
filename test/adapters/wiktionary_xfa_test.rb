# frozen_string_literal: true

require "test_helper"

# Wiktionary-Faliscan: the lang_code "xfa" split of kaikki's wiktextract
# extraction on the shared WiktionaryKaikki base. Trimmed-real fixture: 2
# raw-dump records (sot · haba), selected by rule (README). Stored code xfa.
class WiktionaryXfaTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryXfa
  def kaikki_slug = "wiktionary-xfa"
  def kaikki_filename = "kaikki.org-dictionary-Faliscan.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Faliscan/"
  def kaikki_language = "xfa"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "haba:noun" }
    assert_equal "bean", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "itc-pro" && r.relation == "inherited" })
  end

  def test_a_second_entry_reads_with_its_gloss
    entry = kaikki_document.entries.find { |e| e.entry_id == "sot:verb" }
    assert_equal "third-person plural present active indicative of 𐌄𐌔𐌞 (esú)", entry.gloss
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-xfa"]
    assert_equal Nabu::Adapters::WiktionaryXfa, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "xfa"
  end
end
