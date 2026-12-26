# frozen_string_literal: true

require "test_helper"

# Wiktionary-Zhang-Zhung: the lang_code "xzh" split of kaikki's wiktextract
# extraction on the shared WiktionaryKaikki base. Trimmed-real fixture: 2
# raw-dump records (ཏིང · ཏི), selected by rule (README). Stored code xzh.
class WiktionaryXzhTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryXzh
  def kaikki_slug = "wiktionary-xzh"
  def kaikki_filename = "kaikki.org-dictionary-Zhang-Zhung.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Zhang-Zhung/"
  def kaikki_language = "xzh"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss
    entry = kaikki_document.entries.find { |e| e.entry_id == "ཏིང:noun" }
    assert_equal "water", entry.gloss
    assert_empty entry.reflexes, "the split carries no etymon or descendant"
  end

  def test_the_second_entry_reads_with_its_gloss
    entry = kaikki_document.entries.find { |e| e.entry_id == "ཏི:noun" }
    assert_equal "synonym of ཏིང (ting)", entry.gloss
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-xzh"]
    assert_equal Nabu::Adapters::WiktionaryXzh, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "xzh"
  end
end
