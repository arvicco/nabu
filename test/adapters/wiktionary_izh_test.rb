# frozen_string_literal: true

require "test_helper"

# Wiktionary-test_a_descendant_tree_mints_its_reflex: the lang_code "izh" split
# of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (nu · ääni), selected by rule
# (README). Stored code izh.
class WiktionaryIzhTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryIzh
  def kaikki_slug = "wiktionary-izh"
  def kaikki_filename = "kaikki.org-dictionary-Ingrian.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Ingrian/"
  def kaikki_language = "izh"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "nu:intj" }
    assert_equal "synonym of no (“well”)", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "ru" && r.relation == "borrowed" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "ääni:noun" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "vot" && r.word == "ääni" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-izh"]
    assert_equal Nabu::Adapters::WiktionaryIzh, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-23"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "izh"
  end
end
