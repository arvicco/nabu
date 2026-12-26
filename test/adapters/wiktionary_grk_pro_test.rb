# frozen_string_literal: true

require "test_helper"

# Wiktionary-Proto-Hellenic: the lang_code "grk-pro"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (hens · tréyes), selected by rule
# (README). Stored code grk-pro.
class WiktionaryGrkProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryGrkPro
  def kaikki_slug = "wiktionary-grk-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoHellenic.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-Hellenic/"
  def kaikki_language = "grk-pro"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "hens:num" }
    assert_equal "one", entry.gloss
    etymons = entry.reflexes.select(&:etymon?)
    assert(etymons.any? { |r| r.lang_code == "ine-pro" && r.relation == "derived" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "hens:num" }
    descendants = entry.reflexes.reject(&:etymon?)
    assert(descendants.any? { |r| r.lang_code == "grc" && r.word == "εἷς" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-grk-pro"]
    assert_equal Nabu::Adapters::WiktionaryGrkPro, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "grk-pro"
  end

  def test_the_stored_code_reaches_its_reconstructed_stage
    lects = Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects"))
    assert_equal "grk:pro", lects.resolve("grk-pro"), "the universal codemap row"
    assert lects.reconstructed?("grk:pro")
  end
end
