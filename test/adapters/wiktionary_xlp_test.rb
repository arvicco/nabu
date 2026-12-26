# frozen_string_literal: true

require "test_helper"

# Wiktionary-Lepontic: the lang_code "xlp" split of kaikki's wiktextract
# extraction on the shared WiktionaryKaikki base. Trimmed-real fixture: 2
# raw-dump records (-al · 𐌖𐌉𐌍𐌏𐌌), selected by rule (README). Stored code xlp.
class WiktionaryXlpTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryXlp
  def kaikki_slug = "wiktionary-xlp"
  def kaikki_filename = "kaikki.org-dictionary-Lepontic.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Lepontic/"
  def kaikki_language = "xlp"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "𐌖𐌉𐌍𐌏𐌌:noun" }
    assert_equal "wine", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "la" && r.relation == "borrowed" })
  end

  def test_a_second_entry_reads_with_its_gloss
    entry = kaikki_document.entries.find { |e| e.entry_id == "-al:suffix" }
    assert_equal "romanization of -𐌀𐌋", entry.gloss
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-xlp"]
    assert_equal Nabu::Adapters::WiktionaryXlp, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "xlp"
  end
end
