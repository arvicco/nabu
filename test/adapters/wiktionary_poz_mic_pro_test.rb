# frozen_string_literal: true

require "test_helper"

# Wiktionary-Proto-Micronesian: the lang_code "poz-mic-pro"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (faasa · parane), selected by rule
# (README). Stored code poz-mic-pro.
class WiktionaryPozMicProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryPozMicPro
  def kaikki_slug = "wiktionary-poz-mic-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoMicronesian.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-Micronesian/"
  def kaikki_language = "poz-mic-pro"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "parane:verb" }
    assert_equal "to be brave, be bold", entry.gloss
    etymons = entry.reflexes.select(&:etymon?)
    assert(etymons.any? { |r| r.lang_code == "poz-oce-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "faasa:noun" }
    descendants = entry.reflexes.reject(&:etymon?)
    assert(descendants.any? { |r| r.lang_code == "kos" && r.word == "ah" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-poz-mic-pro"]
    assert_equal Nabu::Adapters::WiktionaryPozMicPro, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-30"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "poz-mic-pro"
  end

  def test_the_stored_code_reaches_its_reconstructed_stage
    lects = Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects"))
    assert_equal "poz-mic:pro", lects.resolve("poz-mic-pro"), "the universal codemap row"
    assert lects.reconstructed?("poz-mic:pro")
  end
end
