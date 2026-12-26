# frozen_string_literal: true

require "test_helper"

# Wiktionary-Proto-Polynesian: the lang_code "poz-pol-pro"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (taŋata · motu), selected by rule
# (README). Stored code poz-pol-pro.
class WiktionaryPozPolProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryPozPolPro
  def kaikki_slug = "wiktionary-poz-pol-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoPolynesian.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-Polynesian/"
  def kaikki_language = "poz-pol-pro"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "taŋata:noun" }
    assert_equal "human being, person", entry.gloss
    etymons = entry.reflexes.select(&:etymon?)
    assert(etymons.any? { |r| r.lang_code == "poz-oce-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "taŋata:noun" }
    descendants = entry.reflexes.reject(&:etymon?)
    assert(descendants.any? { |r| r.lang_code == "haw" && r.word == "kanaka" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-poz-pol-pro"]
    assert_equal Nabu::Adapters::WiktionaryPozPolPro, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "poz-pol-pro"
  end
end
