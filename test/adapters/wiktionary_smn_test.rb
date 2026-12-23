# frozen_string_literal: true

require "test_helper"

# Wiktionary-test_a_descendant_tree_mints_its_reflex: the lang_code "smn" split
# of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (sun · Avveel), selected by rule
# (README). Stored code smn.
class WiktionarySmnTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionarySmn
  def kaikki_slug = "wiktionary-smn"
  def kaikki_filename = "kaikki.org-dictionary-InariSami.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Inari%20Sami/"
  def kaikki_language = "smn"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "sun:pron" }
    assert_equal "he, she, it", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "smi-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "Avveel:name" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "fi" && r.word == "Ivalo" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-smn"]
    assert_equal Nabu::Adapters::WiktionarySmn, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-23"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "smn"
  end
end
