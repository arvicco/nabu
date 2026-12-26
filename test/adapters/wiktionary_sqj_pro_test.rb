# frozen_string_literal: true

require "test_helper"

# Wiktionary-Proto-Albanian: the lang_code "sqj-pro"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (balgā · štanga), selected by rule
# (README). Stored code sqj-pro.
class WiktionarySqjProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionarySqjPro
  def kaikki_slug = "wiktionary-sqj-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoAlbanian.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-Albanian/"
  def kaikki_language = "sqj-pro"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "balgā:noun" }
    assert_equal "manure", entry.gloss
    etymons = entry.reflexes.select(&:etymon?)
    assert(etymons.any? { |r| r.lang_code == "ine-pro" && r.relation == "derived" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "balgā:noun" }
    descendants = entry.reflexes.reject(&:etymon?)
    assert(descendants.any? { |r| r.lang_code == "sq" && r.word == "baljëgë" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-sqj-pro"]
    assert_equal Nabu::Adapters::WiktionarySqjPro, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "sqj-pro"
  end
end
