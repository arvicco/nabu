# frozen_string_literal: true

require "test_helper"

# Wiktionary-test_the_second_entry_reads_with_its_gloss: the lang_code "lud"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (luu · mi), selected by rule
# (README). Stored code lud.
class WiktionaryLudTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryLud
  def kaikki_slug = "wiktionary-lud"
  def kaikki_filename = "kaikki.org-dictionary-Ludian.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Ludian/"
  def kaikki_language = "lud"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "luu:noun" }
    assert_equal "bone", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "urj-fin-pro" && r.relation == "inherited" })
  end

  def test_the_second_entry_reads_with_its_gloss
    entry = kaikki_document.entries.find { |e| e.entry_id == "mi:pron" }
    assert_equal "what", entry.gloss
    assert_equal "lud", entry.language
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-lud"]
    assert_equal Nabu::Adapters::WiktionaryLud, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-23"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "lud"
  end
end
