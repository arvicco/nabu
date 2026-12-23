# frozen_string_literal: true

require "test_helper"

# Wiktionary-test_a_descendant_tree_mints_its_reflex: the lang_code "cy" split
# of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (brown · cwm), selected by rule
# (README). Stored code cym.
class WiktionaryCyTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryCy
  def kaikki_slug = "wiktionary-cy"
  def kaikki_filename = "kaikki.org-dictionary-Welsh.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Welsh/"
  def kaikki_language = "cym"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "brown:adj" }
    assert_equal "brown", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "en" && r.relation == "borrowed" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "cwm:noun" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "en" && r.word == "cwm" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-cy"]
    assert_equal Nabu::Adapters::WiktionaryCy, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-23"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "cy"
  end
end
