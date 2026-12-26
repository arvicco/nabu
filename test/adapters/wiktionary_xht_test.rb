# frozen_string_literal: true

require "test_helper"

# Wiktionary-Hattic: the lang_code "xht" split of kaikki's wiktextract
# extraction on the shared WiktionaryKaikki base. Trimmed-real fixture: 2
# raw-dump records (𒀀𒇷𒅁 · 𒍣𒄿𒅖), selected by rule (README). Stored code xht.
class WiktionaryXhtTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryXht
  def kaikki_slug = "wiktionary-xht"
  def kaikki_filename = "kaikki.org-dictionary-Hattic.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Hattic/"
  def kaikki_language = "xht"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss
    entry = kaikki_document.entries.find { |e| e.entry_id == "𒀀𒇷𒅁:noun" }
    assert_equal "tongue, language", entry.gloss
  end

  def test_a_second_entry_reads_with_its_gloss
    entry = kaikki_document.entries.find { |e| e.entry_id == "𒍣𒄿𒅖:noun" }
    assert_equal "mountain", entry.gloss
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-xht"]
    assert_equal Nabu::Adapters::WiktionaryXht, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "xht"
  end
end
