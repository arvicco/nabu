# frozen_string_literal: true

require "test_helper"

# Wiktionary-Proto-Malayic: the lang_code "poz-mly-pro"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (kami · kamu(ʔ)), selected by rule
# (README). Stored code poz-mly-pro.
class WiktionaryPozMlyProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryPozMlyPro
  def kaikki_slug = "wiktionary-poz-mly-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoMalayic.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-Malayic/"
  def kaikki_language = "poz-mly-pro"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "kamu(ʔ):pron" }
    assert_equal "you, your pl", entry.gloss
    etymons = entry.reflexes.select(&:etymon?)
    assert(etymons.any? { |r| r.lang_code == "poz-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "kami:pron" }
    descendants = entry.reflexes.reject(&:etymon?)
    assert(descendants.any? { |r| r.lang_code == "ms" && r.word == "kami" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-poz-mly-pro"]
    assert_equal Nabu::Adapters::WiktionaryPozMlyPro, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "poz-mly-pro"
  end

  def test_the_stored_code_reaches_its_reconstructed_stage
    lects = Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects"))
    assert_equal "poz-mly:pro", lects.resolve("poz-mly-pro"), "the universal codemap row"
    assert lects.reconstructed?("poz-mly:pro")
  end
end
