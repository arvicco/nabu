# frozen_string_literal: true

require "test_helper"

# Wiktionary-test_a_descendant_tree_mints_its_reflex: the lang_code "bnt-pro"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (njíkɪ̀ · mʊ̀dɪ̀dò), selected by rule
# (README). Stored code bnt-pro.
class WiktionaryBntProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryBntPro
  def kaikki_slug = "wiktionary-bnt-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoBantu.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-Bantu/"
  def kaikki_language = "bnt-pro"
  def kaikki_entry_count = 2

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "njíkɪ̀:noun" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "bnt-ngu-pro" && r.word == "*ínyósí" })
  end

  def test_another_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "mʊ̀dɪ̀dò:noun" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "lon" && r.word == "muundo" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-bnt-pro"]
    assert_equal Nabu::Adapters::WiktionaryBntPro, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-23"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "bnt-pro"
  end
end
