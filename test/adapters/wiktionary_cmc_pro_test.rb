# frozen_string_literal: true

require "test_helper"

# Wiktionary-Proto-Chamic: the lang_code "cmc-pro"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (thɔw · əmraːk), selected by rule
# (README). Stored code cmc-pro.
class WiktionaryCmcProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryCmcPro
  def kaikki_slug = "wiktionary-cmc-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoChamic.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-Chamic/"
  def kaikki_language = "cmc-pro"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "əmraːk:noun" }
    assert_equal "peacock", entry.gloss
    etymons = entry.reflexes.select(&:etymon?)
    assert(etymons.any? { |r| r.lang_code == "mkh-ban-pro" && r.relation == "borrowed" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "thɔw:verb" }
    descendants = entry.reflexes.reject(&:etymon?)
    assert(descendants.any? { |r| r.lang_code == "ace" && r.word == "thée" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-cmc-pro"]
    assert_equal Nabu::Adapters::WiktionaryCmcPro, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-30"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "cmc-pro"
  end

  def test_the_stored_code_reaches_its_reconstructed_stage
    lects = Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects"))
    assert_equal "cmc:pro", lects.resolve("cmc-pro"), "the universal codemap row"
    assert lects.reconstructed?("cmc:pro")
  end
end
