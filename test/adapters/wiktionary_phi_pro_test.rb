# frozen_string_literal: true

require "test_helper"

# Wiktionary-Proto-Philippine: the lang_code "phi-pro"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (qabu · əpat), selected by rule
# (README). Stored code phi-pro.
class WiktionaryPhiProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryPhiPro
  def kaikki_slug = "wiktionary-phi-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoPhilippine.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-Philippine/"
  def kaikki_language = "phi-pro"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "əpat:num" }
    assert_equal "four", entry.gloss
    etymons = entry.reflexes.select(&:etymon?)
    assert(etymons.any? { |r| r.lang_code == "poz-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "qabu:noun" }
    descendants = entry.reflexes.reject(&:etymon?)
    assert(descendants.any? { |r| r.lang_code == "tao" && r.word == "ʔávuʔ" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-phi-pro"]
    assert_equal Nabu::Adapters::WiktionaryPhiPro, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-30"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "phi-pro"
  end

  def test_the_stored_code_reaches_its_reconstructed_stage
    lects = Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects"))
    assert_equal "phi:pro", lects.resolve("phi-pro"), "the universal codemap row"
    assert lects.reconstructed?("phi:pro")
  end
end
