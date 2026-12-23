# frozen_string_literal: true

require "test_helper"

# Wiktionary-test_a_descendant_tree_mints_its_reflex: the lang_code "gez" split
# of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (ኢትዮጵያ · ንጉሥ), selected by rule
# (README). Stored code gez.
class WiktionaryGezTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryGez
  def kaikki_slug = "wiktionary-gez"
  def kaikki_filename = "kaikki.org-dictionary-Geez.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Ge'ez/"
  def kaikki_language = "gez"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "ኢትዮጵያ:name" }
    assert_equal "Ethiopia (a country in East Africa)", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "grc" && r.relation == "borrowed" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "ንጉሥ:noun" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "am" && r.word == "ንጉሥ" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-gez"]
    assert_equal Nabu::Adapters::WiktionaryGez, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-23"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "gez"
  end
end
