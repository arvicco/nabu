# frozen_string_literal: true

require "test_helper"

# Wiktionary-Messapic: the lang_code "cms" split of kaikki's wiktextract
# extraction on the shared WiktionaryKaikki base. Trimmed-real fixture: 2
# raw-dump records (ner · βιλια), selected by rule (README). Stored code cms.
class WiktionaryCmsTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryCms
  def kaikki_slug = "wiktionary-cms"
  def kaikki_filename = "kaikki.org-dictionary-Messapic.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Messapic/"
  def kaikki_language = "cms"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "βιλια:noun" }
    assert_equal "daughter", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "ine-pro" && r.relation == "derived" })
  end

  def test_a_second_entry_reads_with_its_gloss
    entry = kaikki_document.entries.find { |e| e.entry_id == "ner:romanization" }
    assert_equal "romanization of νερ", entry.gloss
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-cms"]
    assert_equal Nabu::Adapters::WiktionaryCms, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "cms"
  end
end
