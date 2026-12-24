# frozen_string_literal: true

require "test_helper"

# Wiktionary-Lycian: the lang_code "xlc"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (𐊍𐊀𐊅𐊀 · 𐊂), selected by rule
# (README). Stored code xlc.
class WiktionaryXlcTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryXlc
  def kaikki_slug = "wiktionary-xlc"
  def kaikki_filename = "kaikki.org-dictionary-Lycian.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Lycian/"
  def kaikki_language = "xlc"
  def kaikki_entry_count = 2

  def test_the_first_entry_reads_with_its_gloss
    entry = kaikki_document.entries.find { |e| e.entry_id == "𐊍𐊀𐊅𐊀:noun" }
    assert_equal "wife", entry.gloss
    assert_equal "xlc", entry.language
  end

  def test_the_second_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "𐊂:character" }
    assert_equal "The third letter of the Lycian alphabet.", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "grc" && r.relation == "derived" })
  end

  def test_the_registry_row_waits_unwired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-xlc"]
    assert_equal Nabu::Adapters::WiktionaryXlc, entry.adapter_class
    refute entry.wired, "wired flips after the verified first sync"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "xlc"
  end
end
