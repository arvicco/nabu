# frozen_string_literal: true

require "test_helper"

# Wiktionary-Primitive Irish: the lang_code "pgl" split of kaikki's wiktextract
# extraction on the shared WiktionaryKaikki base. Trimmed-real fixture: 2
# raw-dump records (ᚐᚅᚋ · ᚔᚅᚔᚌᚓᚅᚐ), selected by rule (README). Stored code pgl.
class WiktionaryPglTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryPgl
  def kaikki_slug = "wiktionary-pgl"
  def kaikki_filename = "kaikki.org-dictionary-PrimitiveIrish.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Primitive%20Irish/"
  def kaikki_language = "pgl"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "ᚐᚅᚋ:noun" }
    assert_equal "name", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "cel-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "ᚔᚅᚔᚌᚓᚅᚐ:noun" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "sga" && r.word == "ingen" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-pgl"]
    assert_equal Nabu::Adapters::WiktionaryPgl, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "pgl"
  end
end
