# frozen_string_literal: true

require "test_helper"

# Wiktionary-Proto-Nguni: the lang_code "bnt-ngu-pro"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (-bala · -bola), selected by rule
# (README). Stored code bnt-ngu-pro.
class WiktionaryBntNguProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryBntNguPro
  def kaikki_slug = "wiktionary-bnt-ngu-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoNguni.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-Nguni/"
  def kaikki_language = "bnt-ngu-pro"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "-bala:verb" }
    assert_equal "to count", entry.gloss
    etymons = entry.reflexes.select(&:etymon?)
    assert(etymons.any? { |r| r.lang_code == "bnt-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "-bola:verb" }
    descendants = entry.reflexes.reject(&:etymon?)
    assert(descendants.any? { |r| r.lang_code == "ss" && r.word == "-bola" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-bnt-ngu-pro"]
    assert_equal Nabu::Adapters::WiktionaryBntNguPro, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-30"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "bnt-ngu-pro"
  end

  def test_the_stored_code_reaches_its_reconstructed_stage
    lects = Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects"))
    assert_equal "bnt-ngu:pro", lects.resolve("bnt-ngu-pro"), "the universal codemap row"
    assert lects.reconstructed?("bnt-ngu:pro")
  end
end
