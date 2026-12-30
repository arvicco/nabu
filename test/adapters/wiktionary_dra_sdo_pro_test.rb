# frozen_string_literal: true

require "test_helper"

# Wiktionary-Proto-South Dravidian I: the lang_code "dra-sdo-pro"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (aṭaykkāy · cirumpu), selected by rule
# (README). Stored code dra-sdo-pro.
class WiktionaryDraSdoProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryDraSdoPro
  def kaikki_slug = "wiktionary-dra-sdo-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoSouthDravidianI.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-South%20Dravidian%20I/"
  def kaikki_language = "dra-sdo-pro"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "cirumpu:noun" }
    assert_equal "black metal; iron", entry.gloss
    etymons = entry.reflexes.select(&:etymon?)
    assert(etymons.any? { |r| r.lang_code == "dra-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "aṭaykkāy:noun" }
    descendants = entry.reflexes.reject(&:etymon?)
    assert(descendants.any? { |r| r.lang_code == "kn" && r.word == "ಅಡಕೆ" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-dra-sdo-pro"]
    assert_equal Nabu::Adapters::WiktionaryDraSdoPro, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-30"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "dra-sdo-pro"
  end

  def test_the_stored_code_reaches_its_reconstructed_stage
    lects = Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects"))
    assert_equal "dra-sdo:pro", lects.resolve("dra-sdo-pro"), "the universal codemap row"
    assert lects.reconstructed?("dra-sdo:pro")
  end
end
