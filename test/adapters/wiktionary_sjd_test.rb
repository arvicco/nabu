# frozen_string_literal: true

require "test_helper"

# Wiktionary-test_a_descendant_tree_mints_its_reflex: the lang_code "sjd" split
# of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (мырр · тӯндар), selected by rule
# (README). Stored code sjd.
class WiktionarySjdTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionarySjd
  def kaikki_slug = "wiktionary-sjd"
  def kaikki_filename = "kaikki.org-dictionary-KildinSami.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Kildin%20Sami/"
  def kaikki_language = "sjd"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "мырр:noun" }
    assert_equal "peace", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "ru" && r.relation == "borrowed" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "тӯндар:noun" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "ru" && r.word == "ту́ндра" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-sjd"]
    assert_equal Nabu::Adapters::WiktionarySjd, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-23"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "sjd"
  end
end
