# frozen_string_literal: true

require "test_helper"

# Wiktionary-test_the_second_entry_reads_with_its_gloss: the lang_code "sje"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (dat · du), selected by rule
# (README). Stored code sje.
class WiktionarySjeTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionarySje
  def kaikki_slug = "wiktionary-sje"
  def kaikki_filename = "kaikki.org-dictionary-PiteSami.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Pite%20Sami/"
  def kaikki_language = "sje"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "dat:pron" }
    assert_equal "this, that", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "smi-pro" && r.relation == "inherited" })
  end

  def test_the_second_entry_reads_with_its_gloss
    entry = kaikki_document.entries.find { |e| e.entry_id == "du:pron" }
    assert_equal "those", entry.gloss
    assert_equal "sje", entry.language
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-sje"]
    assert_equal Nabu::Adapters::WiktionarySje, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-23"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "sje"
  end
end
