# frozen_string_literal: true

require "test_helper"

# Wiktionary-Proto-Dravidian: the lang_code "dra-pro"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (nīr · wariñci), selected by rule
# (README). Stored code dra-pro.
class WiktionaryDraProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryDraPro
  def kaikki_slug = "wiktionary-dra-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoDravidian.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-Dravidian/"
  def kaikki_language = "dra-pro"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss
    entry = kaikki_document.entries.find { |e| e.entry_id == "nīr:noun" }
    assert_equal "water", entry.gloss
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "nīr:noun" }
    descendants = entry.reflexes.reject(&:etymon?)
    assert(descendants.any? { |r| r.lang_code == "tcy" && r.word == "ನೀರ್" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-dra-pro"]
    assert_equal Nabu::Adapters::WiktionaryDraPro, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "dra-pro"
  end
end
