# frozen_string_literal: true

require "test_helper"

# Wiktionary-Proto-Berber: the lang_code "ber-pro"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (e‐ɣăf · e-ɣăst), selected by rule
# (README). Stored code ber-pro.
class WiktionaryBerProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryBerPro
  def kaikki_slug = "wiktionary-ber-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoBerber.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-Berber/"
  def kaikki_language = "ber-pro"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "e-ɣăst:noun" }
    assert_equal "bone", entry.gloss
    etymons = entry.reflexes.select(&:etymon?)
    assert(etymons.any? { |r| r.lang_code == "afa-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "e‐ɣăf:noun" }
    descendants = entry.reflexes.reject(&:etymon?)
    assert(descendants.any? { |r| r.lang_code == "tzm" && r.word == "ⵉⵖⴼ" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-ber-pro"]
    assert_equal Nabu::Adapters::WiktionaryBerPro, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "ber-pro"
  end
end
