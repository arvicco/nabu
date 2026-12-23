# frozen_string_literal: true

require "test_helper"

# Wiktionary-test_the_second_entry_reads_with_its_gloss: the lang_code "sms"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (A · son), selected by rule (README).
# Stored code sms.
class WiktionarySmsTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionarySms
  def kaikki_slug = "wiktionary-sms"
  def kaikki_filename = "kaikki.org-dictionary-SkoltSami.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Skolt%20Sami/"
  def kaikki_language = "sms"
  def kaikki_entry_count = 2

  def test_the_first_entry_reads_with_its_gloss
    entry = kaikki_document.entries.find { |e| e.entry_id == "A:character" }
    assert_equal "The first letter of the Skolt Sami alphabet, written in the Latin script.", entry.gloss
    assert_equal "sms", entry.language
  end

  def test_the_second_entry_reads_with_its_gloss
    entry = kaikki_document.entries.find { |e| e.entry_id == "son:pron" }
    assert_equal "he, she, it", entry.gloss
    assert_equal "sms", entry.language
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-sms"]
    assert_equal Nabu::Adapters::WiktionarySms, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-23"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "sms"
  end
end
