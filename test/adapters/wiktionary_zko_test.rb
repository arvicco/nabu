# frozen_string_literal: true

require "test_helper"

# Wiktionary-test_the_second_entry_reads_with_its_gloss: the lang_code "zko"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (en · amar), selected by rule
# (README). Stored code zko.
class WiktionaryZkoTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryZko
  def kaikki_slug = "wiktionary-zko"
  def kaikki_filename = "kaikki.org-dictionary-Kott.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Kott/"
  def kaikki_language = "zko"
  def kaikki_entry_count = 2

  def test_the_first_entry_reads_with_its_gloss
    entry = kaikki_document.entries.find { |e| e.entry_id == "en:noun" }
    assert_equal "wave, undulation", entry.gloss
    assert_equal "zko", entry.language
  end

  def test_the_second_entry_reads_with_its_gloss
    entry = kaikki_document.entries.find { |e| e.entry_id == "amar:noun" }
    assert_equal "small pit, hollow", entry.gloss
    assert_equal "zko", entry.language
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-zko"]
    assert_equal Nabu::Adapters::WiktionaryZko, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-23"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "zko"
  end
end
