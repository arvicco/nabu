# frozen_string_literal: true

require "test_helper"

# Wiktionary-South Picene: the lang_code "spx" split of kaikki's wiktextract
# extraction on the shared WiktionaryKaikki base. Trimmed-real fixture: 2
# raw-dump records (𐌍𐌄𐌓𐌚 · 𐌌𐌀𐌕𐌄𐌓𐌄𐌑𐌇), selected by rule (README). Stored code spx.
class WiktionarySpxTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionarySpx
  def kaikki_slug = "wiktionary-spx"
  def kaikki_filename = "kaikki.org-dictionary-SouthPicene.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/South%20Picene/"
  def kaikki_language = "spx"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "𐌌𐌀𐌕𐌄𐌓𐌄𐌑𐌇:noun" }
    assert_equal "mother", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "itc-pro" && r.relation == "inherited" })
  end

  def test_a_second_entry_reads_with_its_gloss
    entry = kaikki_document.entries.find { |e| e.entry_id == "𐌍𐌄𐌓𐌚:noun" }
    assert_equal "accusative plural of 𐌍𐌑𐌓 (nír)", entry.gloss
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-spx"]
    assert_equal Nabu::Adapters::WiktionarySpx, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "spx"
  end
end
