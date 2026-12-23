# frozen_string_literal: true

require "test_helper"

# Wiktionary-test_the_second_entry_reads_with_its_gloss: the lang_code "smj"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (en · ja), selected by rule (README).
# Stored code smj.
class WiktionarySmjTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionarySmj
  def kaikki_slug = "wiktionary-smj"
  def kaikki_filename = "kaikki.org-dictionary-LuleSami.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Lule%20Sami/"
  def kaikki_language = "smj"
  def kaikki_entry_count = 2

  def test_the_first_entry_reads_with_its_gloss
    entry = kaikki_document.entries.find { |e| e.entry_id == "en:verb" }
    assert_equal "first-person dual present of ij", entry.gloss
    assert_equal "smj", entry.language
  end

  def test_the_second_entry_reads_with_its_gloss
    entry = kaikki_document.entries.find { |e| e.entry_id == "ja:conj" }
    assert_equal "and", entry.gloss
    assert_equal "smj", entry.language
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-smj"]
    assert_equal Nabu::Adapters::WiktionarySmj, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-23"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "smj"
  end
end
