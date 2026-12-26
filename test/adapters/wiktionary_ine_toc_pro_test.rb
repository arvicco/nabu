# frozen_string_literal: true

require "test_helper"

# Wiktionary-Proto-Tocharian: the lang_code "ine-toc-pro"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (procer · óktu), selected by rule
# (README). Stored code ine-toc-pro.
class WiktionaryIneTocProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryIneTocPro
  def kaikki_slug = "wiktionary-ine-toc-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoTocharian.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-Tocharian/"
  def kaikki_language = "ine-toc-pro"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "procer:noun" }
    assert_equal "brother", entry.gloss
    etymons = entry.reflexes.select(&:etymon?)
    assert(etymons.any? { |r| r.lang_code == "ine-pro" && r.relation == "derived" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "procer:noun" }
    descendants = entry.reflexes.reject(&:etymon?)
    assert(descendants.any? { |r| r.lang_code == "xto" && r.word == "pracar" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-ine-toc-pro"]
    assert_equal Nabu::Adapters::WiktionaryIneTocPro, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "ine-toc-pro"
  end

  def test_the_stored_code_reaches_its_reconstructed_stage
    lects = Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects"))
    assert_equal "ine-toc:pro", lects.resolve("ine-toc-pro"), "the universal codemap row"
    assert lects.reconstructed?("ine-toc:pro")
  end
end
