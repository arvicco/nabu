# frozen_string_literal: true

require "test_helper"

# Wiktionary-Lusitanian: the lang_code "xls" split of kaikki's wiktextract
# extraction on the shared WiktionaryKaikki base. Trimmed-real fixture: 2
# raw-dump records (indi · porcom), selected by rule (README). Stored code xls.
class WiktionaryXlsTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryXls
  def kaikki_slug = "wiktionary-xls"
  def kaikki_filename = "kaikki.org-dictionary-Lusitanian.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Lusitanian/"
  def kaikki_language = "xls"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "porcom:noun" }
    assert_equal "pig", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "ine-pro" && r.relation == "inherited" })
  end

  def test_a_second_entry_reads_with_its_gloss
    entry = kaikki_document.entries.find { |e| e.entry_id == "indi:conj" }
    assert_equal "and", entry.gloss
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-xls"]
    assert_equal Nabu::Adapters::WiktionaryXls, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "xls"
  end
end
