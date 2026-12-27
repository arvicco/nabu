# frozen_string_literal: true

require "test_helper"

# Wiktionary-Mozarabic: the lang_code "mxi" split of kaikki's wiktextract
# extraction on the shared WiktionaryKaikki base. Trimmed-real fixture: 2
# raw-dump records (א · činče), selected by rule (README). Stored code mxi.
class WiktionaryMxiTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryMxi
  def kaikki_slug = "wiktionary-mxi"
  def kaikki_filename = "kaikki.org-dictionary-Mozarabic.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Mozarabic/"
  def kaikki_language = "mxi"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "א:conj" }
    assert_equal "and", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "la" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "činče:noun" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "ca" && r.word == "xinxes" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-mxi"]
    assert_equal Nabu::Adapters::WiktionaryMxi, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "mxi"
  end
end
