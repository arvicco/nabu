# frozen_string_literal: true

require "test_helper"

# Wiktionary-test_the_second_entry_reads_with_its_gloss: the lang_code "itl"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (б · и), selected by rule (README).
# Stored code itl.
class WiktionaryItlTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryItl
  def kaikki_slug = "wiktionary-itl"
  def kaikki_filename = "kaikki.org-dictionary-Itelmen.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Itelmen/"
  def kaikki_language = "itl"
  def kaikki_entry_count = 2

  def test_the_first_entry_reads_with_its_gloss
    entry = kaikki_document.entries.find { |e| e.entry_id == "б:character" }
    assert_equal "The third letter of the Itelmen alphabet, written in the Cyrillic script.", entry.gloss
    assert_equal "itl", entry.language
  end

  def test_the_second_entry_reads_with_its_gloss
    entry = kaikki_document.entries.find { |e| e.entry_id == "и:conj:2" }
    assert_equal "and", entry.gloss
    assert_equal "itl", entry.language
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-itl"]
    assert_equal Nabu::Adapters::WiktionaryItl, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-23"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "itl"
  end
end
