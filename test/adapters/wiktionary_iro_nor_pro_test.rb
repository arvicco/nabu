# frozen_string_literal: true

require "test_helper"

# Wiktionary-Proto-North Iroquoian: the lang_code "iro-nor-pro"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (teʔ · tẽhseʔ), selected by rule
# (README). Stored code iro-nor-pro.
class WiktionaryIroNorProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryIroNorPro
  def kaikki_slug = "wiktionary-iro-nor-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoNorthIroquoian.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-North%20Iroquoian/"
  def kaikki_language = "iro-nor-pro"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "tẽhseʔ:noun" }
    assert_equal "mosquito", entry.gloss
    etymons = entry.reflexes.select(&:etymon?)
    assert(etymons.any? { |r| r.lang_code == "iro-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "teʔ:prefix" }
    descendants = entry.reflexes.reject(&:etymon?)
    assert(descendants.any? { |r| r.lang_code == "moh" && r.word == "te-" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-iro-nor-pro"]
    assert_equal Nabu::Adapters::WiktionaryIroNorPro, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-30"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "iro-nor-pro"
  end

  def test_the_stored_code_reaches_its_reconstructed_stage
    lects = Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects"))
    assert_equal "iro-nor:pro", lects.resolve("iro-nor-pro"), "the universal codemap row"
    assert lects.reconstructed?("iro-nor:pro")
  end
end
