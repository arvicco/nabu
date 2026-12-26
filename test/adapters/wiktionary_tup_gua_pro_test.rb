# frozen_string_literal: true

require "test_helper"

# Wiktionary-Proto-Tupi-Guarani: the lang_code "tup-gua-pro"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (tupã · pɨt͡ʃã), selected by rule
# (README). Stored code tup-gua-pro.
class WiktionaryTupGuaProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryTupGuaPro
  def kaikki_slug = "wiktionary-tup-gua-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoTupiGuarani.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-Tupi-Guarani/"
  def kaikki_language = "tup-gua-pro"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "pɨt͡ʃã:noun" }
    assert_equal "toe", entry.gloss
    etymons = entry.reflexes.select(&:etymon?)
    assert(etymons.any? { |r| r.lang_code == "tup-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "tupã:noun" }
    descendants = entry.reflexes.reject(&:etymon?)
    assert(descendants.any? { |r| r.lang_code == "gn-cls" && r.word == "tȗpȃ́" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-tup-gua-pro"]
    assert_equal Nabu::Adapters::WiktionaryTupGuaPro, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "tup-gua-pro"
  end

  def test_the_stored_code_reaches_its_reconstructed_stage
    lects = Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects"))
    assert_equal "tup-gua:pro", lects.resolve("tup-gua-pro"), "the universal codemap row"
    assert lects.reconstructed?("tup-gua:pro")
  end
end
