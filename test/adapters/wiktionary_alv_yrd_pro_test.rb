# frozen_string_literal: true

require "test_helper"

# Wiktionary-Proto-Yoruboid: the lang_code "alv-yrd-pro"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (ɔ́-wɔ̀ · ó-mĩ), selected by rule
# (README). Stored code alv-yrd-pro.
class WiktionaryAlvYrdProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryAlvYrdPro
  def kaikki_slug = "wiktionary-alv-yrd-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoYoruboid.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-Yoruboid/"
  def kaikki_language = "alv-yrd-pro"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "ó-mĩ:noun" }
    assert_equal "water; body of river", entry.gloss
    etymons = entry.reflexes.select(&:etymon?)
    assert(etymons.any? { |r| r.lang_code == "nic-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "ɔ́-wɔ̀:noun" }
    descendants = entry.reflexes.reject(&:etymon?)
    assert(descendants.any? { |r| r.lang_code == "igl" && r.word == "ọ́wọ̀" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-alv-yrd-pro"]
    assert_equal Nabu::Adapters::WiktionaryAlvYrdPro, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-30"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "alv-yrd-pro"
  end

  def test_the_stored_code_reaches_its_reconstructed_stage
    lects = Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects"))
    assert_equal "alv-yrd:pro", lects.resolve("alv-yrd-pro"), "the universal codemap row"
    assert lects.reconstructed?("alv-yrd:pro")
  end
end
