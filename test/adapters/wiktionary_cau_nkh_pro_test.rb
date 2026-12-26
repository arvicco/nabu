# frozen_string_literal: true

require "test_helper"

# Wiktionary-Proto-Nakh: the lang_code "cau-nkh-pro"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (xeᶰ · borš), selected by rule
# (README). Stored code cau-nkh-pro.
class WiktionaryCauNkhProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryCauNkhPro
  def kaikki_slug = "wiktionary-cau-nkh-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoNakh.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-Nakh/"
  def kaikki_language = "cau-nkh-pro"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "borš:noun" }
    assert_equal "young bull", entry.gloss
    etymons = entry.reflexes.select(&:etymon?)
    assert(etymons.any? { |r| r.lang_code == "xln" && r.relation == "borrowed" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "xeᶰ:noun" }
    descendants = entry.reflexes.reject(&:etymon?)
    assert(descendants.any? { |r| r.lang_code == "bbl" && r.word == "ხეჼ" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-cau-nkh-pro"]
    assert_equal Nabu::Adapters::WiktionaryCauNkhPro, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "cau-nkh-pro"
  end
end
