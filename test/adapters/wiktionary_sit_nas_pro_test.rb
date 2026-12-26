# frozen_string_literal: true

require "test_helper"

# Wiktionary-Proto-Naish: the lang_code "sit-nas-pro"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (pal · sak), selected by rule
# (README). Stored code sit-nas-pro.
class WiktionarySitNasProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionarySitNasPro
  def kaikki_slug = "wiktionary-sit-nas-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoNaish.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-Naish/"
  def kaikki_language = "sit-nas-pro"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "pal:noun" }
    assert_equal "frog", entry.gloss
    etymons = entry.reflexes.select(&:etymon?)
    assert(etymons.any? { |r| r.lang_code == "sit-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "pal:noun" }
    descendants = entry.reflexes.reject(&:etymon?)
    assert(descendants.any? { |r| r.lang_code == "nxq" && r.word == "ba" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-sit-nas-pro"]
    assert_equal Nabu::Adapters::WiktionarySitNasPro, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "sit-nas-pro"
  end

  def test_the_stored_code_reaches_its_reconstructed_stage
    lects = Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects"))
    assert_equal "sit-nas:pro", lects.resolve("sit-nas-pro"), "the universal codemap row"
    assert lects.reconstructed?("sit-nas:pro")
  end
end
