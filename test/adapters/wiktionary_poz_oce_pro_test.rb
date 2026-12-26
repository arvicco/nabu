# frozen_string_literal: true

require "test_helper"

# Wiktionary-Proto-Oceanic: the lang_code "poz-oce-pro"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (pat · masakit), selected by rule
# (README). Stored code poz-oce-pro.
class WiktionaryPozOceProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryPozOcePro
  def kaikki_slug = "wiktionary-poz-oce-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoOceanic.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-Oceanic/"
  def kaikki_language = "poz-oce-pro"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "masakit:adj" }
    assert_equal "sick, painful", entry.gloss
    etymons = entry.reflexes.select(&:etymon?)
    assert(etymons.any? { |r| r.lang_code == "poz-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "pat:num" }
    descendants = entry.reflexes.reject(&:etymon?)
    assert(descendants.any? { |r| r.lang_code == "wuv" && r.word == "fa" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-poz-oce-pro"]
    assert_equal Nabu::Adapters::WiktionaryPozOcePro, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "poz-oce-pro"
  end
end
