# frozen_string_literal: true

require "test_helper"

# Wiktionary-Proto-Austronesian: the lang_code "map-pro"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records ((i-)aku · (i-)kaSu), selected by rule
# (README). Stored code map-pro.
class WiktionaryMapProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryMapPro
  def kaikki_slug = "wiktionary-map-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoAustronesian.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-Austronesian/"
  def kaikki_language = "map-pro"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss
    entry = kaikki_document.entries.find { |e| e.entry_id == "(i-)aku:pron" }
    assert_equal "I (personal pronoun)", entry.gloss
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "(i-)aku:pron" }
    descendants = entry.reflexes.reject(&:etymon?)
    assert(descendants.any? { |r| r.lang_code == "und" && r.word == "*-́aku" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-map-pro"]
    assert_equal Nabu::Adapters::WiktionaryMapPro, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "map-pro"
  end
end
