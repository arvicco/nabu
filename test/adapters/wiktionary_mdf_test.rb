# frozen_string_literal: true

require "test_helper"

# Wiktionary-test_the_second_entry_reads_with_its_gloss: the lang_code "mdf"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (он · да), selected by rule (README).
# Stored code mdf.
class WiktionaryMdfTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryMdf
  def kaikki_slug = "wiktionary-mdf"
  def kaikki_filename = "kaikki.org-dictionary-Moksha.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Moksha/"
  def kaikki_language = "mdf"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "он:noun" }
    assert_equal "sleep", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "urj-mdv-pro" && r.relation == "inherited" })
  end

  def test_the_second_entry_reads_with_its_gloss
    entry = kaikki_document.entries.find { |e| e.entry_id == "да:adv" }
    assert_equal "yes", entry.gloss
    assert_equal "mdf", entry.language
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-mdf"]
    assert_equal Nabu::Adapters::WiktionaryMdf, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-23"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "mdf"
  end
end
