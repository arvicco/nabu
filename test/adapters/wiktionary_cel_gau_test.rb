# frozen_string_literal: true

require "test_helper"

# Wiktionary-Gaulish: the lang_code "cel-gau" split of kaikki's wiktextract
# extraction on the shared WiktionaryKaikki base. Trimmed-real fixture: 2
# raw-dump records (nu · benna), selected by rule (README). Stored code cel-gau.
class WiktionaryCelGauTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryCelGau
  def kaikki_slug = "wiktionary-cel-gau"
  def kaikki_filename = "kaikki.org-dictionary-Gaulish.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Gaulish/"
  def kaikki_language = "cel-gau"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "nu:adv" }
    assert_equal "now", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "cel-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "benna:noun" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "la" && r.word == "benna" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-cel-gau"]
    assert_equal Nabu::Adapters::WiktionaryCelGau, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "cel-gau"
  end
end
