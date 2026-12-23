# frozen_string_literal: true

require "test_helper"

# Wiktionary-test_a_descendant_tree_mints_its_reflex: the lang_code "okz" split
# of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (នគរ · អាទិត្យ), selected by rule
# (README). Stored code okz.
class WiktionaryOkzTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryOkz
  def kaikki_slug = "wiktionary-okz"
  def kaikki_filename = "kaikki.org-dictionary-OldKhmer.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Old%20Khmer/"
  def kaikki_language = "okz"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "នគរ:noun" }
    assert_equal "capital, royal city", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "sa" && r.relation == "derived" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "អាទិត្យ:noun" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "km" && r.word == "អាទិត្យ" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-okz"]
    assert_equal Nabu::Adapters::WiktionaryOkz, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-23"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "okz"
  end
end
