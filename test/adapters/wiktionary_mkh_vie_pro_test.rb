# frozen_string_literal: true

require "test_helper"

# Wiktionary-Proto-Vietic: the lang_code "mkh-vie-pro"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (ʔɛːŋ · pəs), selected by rule
# (README). Stored code mkh-vie-pro.
class WiktionaryMkhVieProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryMkhViePro
  def kaikki_slug = "wiktionary-mkh-vie-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoVietic.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-Vietic/"
  def kaikki_language = "mkh-vie-pro"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "pəs:num" }
    assert_equal "seven", entry.gloss
    etymons = entry.reflexes.select(&:etymon?)
    assert(etymons.any? { |r| r.lang_code == "aav-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "ʔɛːŋ:noun" }
    descendants = entry.reflexes.reject(&:etymon?)
    assert(descendants.any? { |r| r.lang_code == "mtq" && r.word == "èng" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-mkh-vie-pro"]
    assert_equal Nabu::Adapters::WiktionaryMkhViePro, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "mkh-vie-pro"
  end
end
