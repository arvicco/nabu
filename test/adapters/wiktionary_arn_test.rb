# frozen_string_literal: true

require "test_helper"

# Wiktionary-test_a_descendant_tree_mints_its_reflex: the lang_code "arn" split
# of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (toki · ruka), selected by rule
# (README). Stored code arn.
class WiktionaryArnTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryArn
  def kaikki_slug = "wiktionary-arn"
  def kaikki_filename = "kaikki.org-dictionary-Mapudungun.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Mapudungun/"
  def kaikki_language = "arn"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "toki:noun" }
    assert_equal "Mapuche leader during times of war, commander.", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "poz-pol-pro" && r.relation == "derived" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "ruka:noun" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "es" && r.word == "ruca" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-arn"]
    assert_equal Nabu::Adapters::WiktionaryArn, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-23"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "arn"
  end
end
