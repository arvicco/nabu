# frozen_string_literal: true

require "test_helper"

# Wiktionary-Proto-Mari: the lang_code "chm-pro"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (ik · šur), selected by rule
# (README). Stored code chm-pro.
class WiktionaryChmProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryChmPro
  def kaikki_slug = "wiktionary-chm-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoMari.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-Mari/"
  def kaikki_language = "chm-pro"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "ik:num" }
    assert_equal "one", entry.gloss
    etymons = entry.reflexes.select(&:etymon?)
    assert(etymons.any? { |r| r.lang_code == "urj-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "šur:noun" }
    descendants = entry.reflexes.reject(&:etymon?)
    assert(descendants.any? { |r| r.lang_code == "mhr" && r.word == "шур" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-chm-pro"]
    assert_equal Nabu::Adapters::WiktionaryChmPro, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-30"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "chm-pro"
  end

  def test_the_stored_code_reaches_its_reconstructed_stage
    lects = Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects"))
    assert_equal "chm:pro", lects.resolve("chm-pro"), "the universal codemap row"
    assert lects.reconstructed?("chm:pro")
  end
end
