# frozen_string_literal: true

require "test_helper"

# Wiktionary-Elamite: the lang_code "elx" split of kaikki's wiktextract
# extraction on the shared WiktionaryKaikki base. Trimmed-real fixture: 2
# raw-dump records (𒁾 · 𒌑𒅁𒊏𒌅𒅖), selected by rule (README). Stored code elx.
class WiktionaryElxTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryElx
  def kaikki_slug = "wiktionary-elx"
  def kaikki_filename = "kaikki.org-dictionary-Elamite.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Elamite/"
  def kaikki_language = "elx"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "𒌑𒅁𒊏𒌅𒅖:name" }
    assert_equal "Euphrates", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "peo" && r.relation == "borrowed" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "𒁾:noun" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "peo" && r.word == "𐎮𐎡𐎱𐎡" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-elx"]
    assert_equal Nabu::Adapters::WiktionaryElx, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "elx"
  end
end
