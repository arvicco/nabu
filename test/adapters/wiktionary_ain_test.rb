# frozen_string_literal: true

require "test_helper"

# Wiktionary-test_a_descendant_tree_mints_its_reflex: the lang_code "ain" split
# of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (sake · ラッコ), selected by rule
# (README). Stored code ain.
class WiktionaryAinTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryAin
  def kaikki_slug = "wiktionary-ain"
  def kaikki_filename = "kaikki.org-dictionary-Ainu.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Ainu/"
  def kaikki_language = "ain"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "sake:noun:2" }
    assert_equal "sake (alcoholic drink made of rice)", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "ja" && r.relation == "borrowed" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "ラッコ:noun" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "ja" && r.word == "ラッコ" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-ain"]
    assert_equal Nabu::Adapters::WiktionaryAin, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-23"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "ain"
  end
end
