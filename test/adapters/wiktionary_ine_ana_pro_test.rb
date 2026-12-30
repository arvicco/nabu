# frozen_string_literal: true

require "test_helper"

# Wiktionary-Proto-Anatolian: the lang_code "ine-ana-pro"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (ʔúǵ · ʔsṓnts), selected by rule
# (README). Stored code ine-ana-pro.
class WiktionaryIneAnaProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryIneAnaPro
  def kaikki_slug = "wiktionary-ine-ana-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoAnatolian.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-Anatolian/"
  def kaikki_language = "ine-ana-pro"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "ʔúǵ:pron" }
    assert_equal "I", entry.gloss
    etymons = entry.reflexes.select(&:etymon?)
    assert(etymons.any? { |r| r.lang_code == "ine-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "ʔsṓnts:noun" }
    descendants = entry.reflexes.reject(&:etymon?)
    assert(descendants.any? { |r| r.lang_code == "hit" && r.word == "𒀀𒊭𒀀𒀭𒍝" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-ine-ana-pro"]
    assert_equal Nabu::Adapters::WiktionaryIneAnaPro, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-30"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "ine-ana-pro"
  end

  def test_the_stored_code_reaches_its_reconstructed_stage
    lects = Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects"))
    assert_equal "ine-ana:pro", lects.resolve("ine-ana-pro"), "the universal codemap row"
    assert lects.reconstructed?("ine-ana:pro")
  end
end
