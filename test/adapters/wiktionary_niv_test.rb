# frozen_string_literal: true

require "test_helper"

# Wiktionary-test_a_descendant_tree_mints_its_reflex: the lang_code "niv" split
# of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (обезьяна · чаӽ), selected by rule
# (README). Stored code niv.
class WiktionaryNivTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryNiv
  def kaikki_slug = "wiktionary-niv"
  def kaikki_filename = "kaikki.org-dictionary-Nivkh.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Nivkh/"
  def kaikki_language = "niv"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "обезьяна:noun" }
    assert_equal "monkey", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "ru" && r.relation == "borrowed" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "чаӽ:noun" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "gld" && r.word == "сако" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-niv"]
    assert_equal Nabu::Adapters::WiktionaryNiv, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-23"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "niv"
  end
end
