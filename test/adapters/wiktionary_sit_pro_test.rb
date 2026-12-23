# frozen_string_literal: true

require "test_helper"

# Wiktionary-test_a_descendant_tree_mints_its_reflex: the lang_code "sit-pro"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (ŋa · pV-rjat), selected by rule
# (README). Stored code sit-pro.
class WiktionarySitProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionarySitPro
  def kaikki_slug = "wiktionary-sit-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoSinoTibetan.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-Sino-Tibetan/"
  def kaikki_language = "sit-pro"
  def kaikki_entry_count = 2

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "ŋa:pron" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "och" && r.word == "吾" })
  end

  def test_another_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "pV-rjat:num" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "zh" && r.word == "八" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-sit-pro"]
    assert_equal Nabu::Adapters::WiktionarySitPro, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-23"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "sit-pro"
  end
end
