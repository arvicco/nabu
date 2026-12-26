# frozen_string_literal: true

require "test_helper"

# Wiktionary-Phrygian: the lang_code "xpg" split of kaikki's wiktextract
# extraction on the shared WiktionaryKaikki base. Trimmed-real fixture: 2
# raw-dump records (ad · Μιδας), selected by rule (README). Stored code xpg.
class WiktionaryXpgTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryXpg
  def kaikki_slug = "wiktionary-xpg"
  def kaikki_filename = "kaikki.org-dictionary-Phrygian.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Phrygian/"
  def kaikki_language = "xpg"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "ad:prep" }
    assert_equal "to, at, by", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "ine-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "Μιδας:name" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "grc" && r.word == "Μίδας" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-xpg"]
    assert_equal Nabu::Adapters::WiktionaryXpg, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "xpg"
  end
end
