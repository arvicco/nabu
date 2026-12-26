# frozen_string_literal: true

require "test_helper"

# Wiktionary-Oscan: the lang_code "osc" split of kaikki's wiktextract
# extraction on the shared WiktionaryKaikki base. Trimmed-real fixture: 2
# raw-dump records (molto · 𐌅𐌝𐌕𐌄𐌋𐌉𐌞), selected by rule (README). Stored code osc.
class WiktionaryOscTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryOsc
  def kaikki_slug = "wiktionary-osc"
  def kaikki_filename = "kaikki.org-dictionary-Oscan.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Oscan/"
  def kaikki_language = "osc"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "molto:noun" }
    assert_equal "fine", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "itc-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "𐌅𐌝𐌕𐌄𐌋𐌉𐌞:name" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "grc" && r.word == "Ῑ̓τᾰλῐ́ᾱ" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-osc"]
    assert_equal Nabu::Adapters::WiktionaryOsc, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "osc"
  end
end
