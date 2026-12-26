# frozen_string_literal: true

require "test_helper"

# Wiktionary-Old South Arabian: the lang_code "sem-srb" split of kaikki's wiktextract
# extraction on the shared WiktionaryKaikki base. Trimmed-real fixture: 2
# raw-dump records (𐩱𐩭𐩩 · 𐩪𐩷𐩧), selected by rule (README). Stored code sem-srb.
class WiktionarySemSrbTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionarySemSrb
  def kaikki_slug = "wiktionary-sem-srb"
  def kaikki_filename = "kaikki.org-dictionary-OldSouthArabian.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Old%20South%20Arabian/"
  def kaikki_language = "sem-srb"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "𐩱𐩭𐩩:noun" }
    assert_equal "sister", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "sem-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "𐩪𐩷𐩧:verb" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "ar" && r.word == "سَطَرَ" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-sem-srb"]
    assert_equal Nabu::Adapters::WiktionarySemSrb, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "sem-srb"
  end
end
