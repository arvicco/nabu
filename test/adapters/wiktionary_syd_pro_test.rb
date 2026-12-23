# frozen_string_literal: true

require "test_helper"

# Wiktionary-test_a_descendant_tree_mints_its_reflex: the lang_code "syd-pro"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (pajmå · lë), selected by rule
# (README). Stored code syd-pro.
class WiktionarySydProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionarySydPro
  def kaikki_slug = "wiktionary-syd-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoSamoyedic.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-Samoyedic/"
  def kaikki_language = "syd-pro"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "pajmå:noun" }
    assert_equal "boot", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "trk-pro" && r.relation == "borrowed" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "lë:noun" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "nio" && r.word == "лаа" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-syd-pro"]
    assert_equal Nabu::Adapters::WiktionarySydPro, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-23"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "syd-pro"
  end
end
