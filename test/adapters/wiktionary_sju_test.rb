# frozen_string_literal: true

require "test_helper"

# Wiktionary-Ume Sami: the lang_code "sju"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (jah · hålla), selected by rule
# (README). Stored code sju.
class WiktionarySjuTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionarySju
  def kaikki_slug = "wiktionary-sju"
  def kaikki_filename = "kaikki.org-dictionary-UmeSami.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Ume%20Sami/"
  def kaikki_language = "sju"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "jah:conj" }
    assert_equal "and", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "gem-pro" && r.relation == "derived" })
  end

  def test_the_second_entry_reads_with_its_gloss
    entry = kaikki_document.entries.find { |e| e.entry_id == "hålla:noun" }
    assert_equal "speech", entry.gloss
    assert_equal "sju", entry.language
  end

  def test_the_registry_row_waits_unwired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-sju"]
    assert_equal Nabu::Adapters::WiktionarySju, entry.adapter_class
    refute entry.wired, "wired flips after the verified first sync"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "sju"
  end
end
