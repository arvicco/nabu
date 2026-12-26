# frozen_string_literal: true

require "test_helper"

# Wiktionary-Classical Mongolian: the lang_code "cmg" split of kaikki's wiktextract
# extraction on the shared WiktionaryKaikki base. Trimmed-real fixture: 2
# raw-dump records (ᠬᠠᠭᠠᠨ · ᠠᠷᠰᠯᠠᠩ), selected by rule (README). Stored code cmg.
class WiktionaryCmgTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryCmg
  def kaikki_slug = "wiktionary-cmg"
  def kaikki_filename = "kaikki.org-dictionary-ClassicalMongolian.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Classical%20Mongolian/"
  def kaikki_language = "cmg"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "ᠠᠷᠰᠯᠠᠩ:noun" }
    assert_equal "lion", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "trk-pro" && r.relation == "derived" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "ᠬᠠᠭᠠᠨ:noun" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "ykh" && r.word == "хаан" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-cmg"]
    assert_equal Nabu::Adapters::WiktionaryCmg, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "cmg"
  end
end
