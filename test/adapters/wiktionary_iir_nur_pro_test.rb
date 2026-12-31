# frozen_string_literal: true

require "test_helper"

# Wiktionary-Proto-Nuristani: the lang_code "iir-nur-pro"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (āpa · bīya), selected by rule
# (README). Stored code iir-nur-pro.
class WiktionaryIirNurProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryIirNurPro
  def kaikki_slug = "wiktionary-iir-nur-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoNuristani.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-Nuristani/"
  def kaikki_language = "iir-nur-pro"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "āpa:noun" }
    assert_equal "water", entry.gloss
    etymons = entry.reflexes.select(&:etymon?)
    assert(etymons.any? { |r| r.lang_code == "iir-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "bīya:noun" }
    descendants = entry.reflexes.reject(&:etymon?)
    assert(descendants.any? { |r| r.lang_code == "ask" && r.word == "bī" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-iir-nur-pro"]
    assert_equal Nabu::Adapters::WiktionaryIirNurPro, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-30"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "iir-nur-pro"
  end

  def test_the_stored_code_reaches_its_reconstructed_stage
    lects = Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects"))
    assert_equal "iir-nur:pro", lects.resolve("iir-nur-pro"), "the universal codemap row"
    assert lects.reconstructed?("iir-nur:pro")
  end
end
