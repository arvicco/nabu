# frozen_string_literal: true

require "test_helper"

# Wiktionary-Proto-Saka: the lang_code "xsc-sak-pro"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (brāδe · gēθa), selected by rule
# (README). Stored code xsc-sak-pro.
class WiktionaryXscSakProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryXscSakPro
  def kaikki_slug = "wiktionary-xsc-sak-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoSaka.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-Saka/"
  def kaikki_language = "xsc-sak-pro"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "brāδe:noun" }
    assert_equal "brother", entry.gloss
    etymons = entry.reflexes.select(&:etymon?)
    assert(etymons.any? { |r| r.lang_code == "xsc-skw-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "gēθa:noun" }
    descendants = entry.reflexes.reject(&:etymon?)
    assert(descendants.any? { |r| r.lang_code == "txb" && r.word == "keto" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-xsc-sak-pro"]
    assert_equal Nabu::Adapters::WiktionaryXscSakPro, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-30"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "xsc-sak-pro"
  end

  def test_the_stored_code_reaches_its_reconstructed_stage
    lects = Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects"))
    assert_equal "xsc-sak:pro", lects.resolve("xsc-sak-pro"), "the universal codemap row"
    assert lects.reconstructed?("xsc-sak:pro")
  end
end
