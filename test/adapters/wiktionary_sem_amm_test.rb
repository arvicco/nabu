# frozen_string_literal: true

require "test_helper"

# Wiktionary-Ammonite: the lang_code "sem-amm" split of kaikki's wiktextract
# extraction on the shared WiktionaryKaikki base. Trimmed-real fixture: 2
# raw-dump records (𐤀𐤁 · 𐤌𐤋𐤊), selected by rule (README). Stored code sem-amm.
class WiktionarySemAmmTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionarySemAmm
  def kaikki_slug = "wiktionary-sem-amm"
  def kaikki_filename = "kaikki.org-dictionary-Ammonite.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Ammonite/"
  def kaikki_language = "sem-amm"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "𐤀𐤁:noun" }
    assert_equal "father", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "sem-pro" && r.relation == "inherited" })
  end

  def test_the_second_entry_reads_with_its_gloss
    entry = kaikki_document.entries.find { |e| e.entry_id == "𐤌𐤋𐤊:noun:1" }
    assert_equal "king", entry.gloss
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-sem-amm"]
    assert_equal Nabu::Adapters::WiktionarySemAmm, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "sem-amm"
  end
end
