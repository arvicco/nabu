# frozen_string_literal: true

require "test_helper"

# Wiktionary-Southern Sami: the lang_code "sma"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (jah · goeksege), selected by rule
# (README). Stored code sma.
class WiktionarySmaTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionarySma
  def kaikki_slug = "wiktionary-sma"
  def kaikki_filename = "kaikki.org-dictionary-SouthernSami.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Southern%20Sami/"
  def kaikki_language = "sma"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "jah:conj" }
    assert_equal "and", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "gem-pro" && r.relation == "derived" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "goeksege:noun" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "sv" && r.word == "koxik" })
  end

  def test_the_registry_row_waits_unwired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-sma"]
    assert_equal Nabu::Adapters::WiktionarySma, entry.adapter_class
    refute entry.wired, "wired flips after the verified first sync"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "sma"
  end
end
