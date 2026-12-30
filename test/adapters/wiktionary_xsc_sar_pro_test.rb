# frozen_string_literal: true

require "test_helper"

# Wiktionary-Proto-Sarmatian: the lang_code "xsc-sar-pro"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (Aspaurug · Āllān), selected by rule
# (README). Stored code xsc-sar-pro.
class WiktionaryXscSarProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryXscSarPro
  def kaikki_slug = "wiktionary-xsc-sar-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoSarmatian.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-Sarmatian/"
  def kaikki_language = "xsc-sar-pro"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "Aspaurug:name" }
    assert_equal "a male given name", entry.gloss
    etymons = entry.reflexes.select(&:etymon?)
    assert(etymons.any? { |r| r.lang_code == "xsc-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "Āllān:name" }
    descendants = entry.reflexes.reject(&:etymon?)
    assert(descendants.any? { |r| r.lang_code == "xln" && r.word == "*Allan" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-xsc-sar-pro"]
    assert_equal Nabu::Adapters::WiktionaryXscSarPro, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-30"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "xsc-sar-pro"
  end

  def test_the_stored_code_reaches_its_reconstructed_stage
    lects = Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects"))
    assert_equal "xsc-sar:pro", lects.resolve("xsc-sar-pro"), "the universal codemap row"
    assert lects.reconstructed?("xsc-sar:pro")
  end
end
