# frozen_string_literal: true

require "test_helper"

# Wiktionary-Old Mon: the lang_code "omx" split of kaikki's wiktextract
# extraction on the shared WiktionaryKaikki base. Trimmed-real fixture: 2
# raw-dump records (မည် · သရဳရ), selected by rule (README). Stored code omx.
class WiktionaryOmxTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryOmx
  def kaikki_slug = "wiktionary-omx"
  def kaikki_filename = "kaikki.org-dictionary-OldMon.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Old%20Mon/"
  def kaikki_language = "omx"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "မည်:name" }
    assert_equal "Mon.", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "pi" && r.relation == "borrowed" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "သရဳရ:noun" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "mnw" && r.word == "သရဳရ" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-omx"]
    assert_equal Nabu::Adapters::WiktionaryOmx, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "omx"
  end
end
