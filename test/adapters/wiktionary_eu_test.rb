# frozen_string_literal: true

require "test_helper"

# Wiktionary-test_a_descendant_tree_mints_its_reflex: the lang_code "eu" split
# of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (radio · su), selected by rule
# (README). Stored code eus.
class WiktionaryEuTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryEu
  def kaikki_slug = "wiktionary-eu"
  def kaikki_filename = "kaikki.org-dictionary-Basque.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Basque/"
  def kaikki_language = "eus"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "radio:noun:1" }
    assert_equal "radium", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "es" && r.relation == "borrowed" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "su:noun" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "ca" && r.word == "socarrat" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-eu"]
    assert_equal Nabu::Adapters::WiktionaryEu, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-23"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "eu"
  end
end
