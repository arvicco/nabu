# frozen_string_literal: true

require "test_helper"

# Wiktionary-test_the_second_entry_reads_with_its_gloss: the lang_code "hai"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (dáng · masmúus), selected by rule
# (README). Stored code hai.
class WiktionaryHaiTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryHai
  def kaikki_slug = "wiktionary-hai"
  def kaikki_filename = "kaikki.org-dictionary-Haida.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Haida/"
  def kaikki_language = "hai"
  def kaikki_entry_count = 2

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "dáng:pron" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "hdn" && r.word == "dang" })
  end

  def test_the_second_entry_reads_with_its_gloss
    entry = kaikki_document.entries.find { |e| e.entry_id == "masmúus:noun" }
    assert_equal "cow, bull, steer", entry.gloss
    assert_equal "hai", entry.language
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-hai"]
    assert_equal Nabu::Adapters::WiktionaryHai, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-23"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "hai"
  end
end
