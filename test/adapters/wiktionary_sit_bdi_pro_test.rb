# frozen_string_literal: true

require "test_helper"

# Wiktionary-Proto-Bodish: the lang_code "sit-bdi-pro"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (win · (d)ŋul), selected by rule
# (README). Stored code sit-bdi-pro.
class WiktionarySitBdiProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionarySitBdiPro
  def kaikki_slug = "wiktionary-sit-bdi-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoBodish.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-Bodish/"
  def kaikki_language = "sit-bdi-pro"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "(d)ŋul:noun" }
    assert_equal "silver", entry.gloss
    etymons = entry.reflexes.select(&:etymon?)
    assert(etymons.any? { |r| r.lang_code == "sit-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "win:verb" }
    descendants = entry.reflexes.reject(&:etymon?)
    assert(descendants.any? { |r| r.lang_code == "dz" && r.word == "ཨིན" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-sit-bdi-pro"]
    assert_equal Nabu::Adapters::WiktionarySitBdiPro, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "sit-bdi-pro"
  end

  def test_the_stored_code_reaches_its_reconstructed_stage
    lects = Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects"))
    assert_equal "sit-bdi:pro", lects.resolve("sit-bdi-pro"), "the universal codemap row"
    assert lects.reconstructed?("sit-bdi:pro")
  end
end
