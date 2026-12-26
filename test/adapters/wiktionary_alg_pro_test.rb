# frozen_string_literal: true

require "test_helper"

# Wiktionary-Proto-Algonquian: the lang_code "alg-pro"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (aθko·ka · eθkwe·wa), selected by rule
# (README). Stored code alg-pro.
class WiktionaryAlgProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryAlgPro
  def kaikki_slug = "wiktionary-alg-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoAlgonquian.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-Algonquian/"
  def kaikki_language = "alg-pro"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss
    entry = kaikki_document.entries.find { |e| e.entry_id == "aθko·ka:noun" }
    assert_equal "snake", entry.gloss
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "aθko·ka:noun" }
    descendants = entry.reflexes.reject(&:etymon?)
    assert(descendants.any? { |r| r.lang_code == "arp" && r.word == "siisiiyei" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-alg-pro"]
    assert_equal Nabu::Adapters::WiktionaryAlgPro, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "alg-pro"
  end
end
