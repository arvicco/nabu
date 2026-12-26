# frozen_string_literal: true

require "test_helper"

# Wiktionary-Proto-Tungusic: the lang_code "tuw-pro"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (palụka · xilŋü), selected by rule
# (README). Stored code tuw-pro.
class WiktionaryTuwProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryTuwPro
  def kaikki_slug = "wiktionary-tuw-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoTungusic.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-Tungusic/"
  def kaikki_language = "tuw-pro"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "palụka:noun" }
    assert_equal "hammer", entry.gloss
    etymons = entry.reflexes.select(&:etymon?)
    assert(etymons.any? { |r| r.lang_code == "xgn-pro" && r.relation == "derived" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "palụka:noun" }
    descendants = entry.reflexes.reject(&:etymon?)
    assert(descendants.any? { |r| r.lang_code == "mnc" && r.word == "ᡶᠣᠯᡥᠣ" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-tuw-pro"]
    assert_equal Nabu::Adapters::WiktionaryTuwPro, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "tuw-pro"
  end
end
