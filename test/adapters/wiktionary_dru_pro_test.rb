# frozen_string_literal: true

require "test_helper"

# Wiktionary-Proto-Rukai: the lang_code "dru-pro"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (abo · looŋo), selected by rule
# (README). Stored code dru-pro.
class WiktionaryDruProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryDruPro
  def kaikki_slug = "wiktionary-dru-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoRukai.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-Rukai/"
  def kaikki_language = "dru-pro"
  def kaikki_entry_count = 2

  # The split carries no typed etymon: the entry reads with its gloss.
  def test_a_known_entry_reads_with_its_gloss
    entry = kaikki_document.entries.find { |e| e.entry_id == "abo:noun" }
    assert_equal "ash (solid remains of a fire)", entry.gloss
    assert_empty entry.reflexes.select(&:etymon?)
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "looŋo:noun" }
    descendants = entry.reflexes.reject(&:etymon?)
    assert(descendants.any? { |r| r.lang_code == "dru" && r.word == "luungu" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-dru-pro"]
    assert_equal Nabu::Adapters::WiktionaryDruPro, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-30"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "dru-pro"
  end

  def test_the_stored_code_reaches_its_reconstructed_stage
    lects = Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects"))
    assert_equal "dru:pro", lects.resolve("dru-pro"), "the universal codemap row"
    assert lects.reconstructed?("dru:pro")
  end
end
