# frozen_string_literal: true

require "test_helper"

# Wiktionary-Western Mari: the lang_code "mrj"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (б · нер), selected by rule
# (README). Stored code mrj.
class WiktionaryMrjTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryMrj
  def kaikki_slug = "wiktionary-mrj"
  def kaikki_filename = "kaikki.org-dictionary-WesternMari.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Western%20Mari/"
  def kaikki_language = "mrj"
  def kaikki_entry_count = 2

  def test_the_first_entry_reads_with_its_gloss
    entry = kaikki_document.entries.find { |e| e.entry_id == "б:character" }
    assert_equal "The third letter of the Western Mari alphabet, written in the Cyrillic script.", entry.gloss
    assert_equal "mrj", entry.language
  end

  def test_the_second_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "нер:noun" }
    assert_equal "nose", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "chm-pro" && r.relation == "inherited" })
  end

  def test_the_registry_row_waits_unwired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-mrj"]
    assert_equal Nabu::Adapters::WiktionaryMrj, entry.adapter_class
    refute entry.wired, "wired flips after the verified first sync"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "mrj"
  end
end
