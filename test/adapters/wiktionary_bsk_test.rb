# frozen_string_literal: true

require "test_helper"

# Wiktionary-test_a_descendant_tree_mints_its_reflex: the lang_code "bsk" split
# of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (ام · برݸشسکݵ), selected by rule
# (README). Stored code bsk.
class WiktionaryBskTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryBsk
  def kaikki_slug = "wiktionary-bsk"
  def kaikki_filename = "kaikki.org-dictionary-Burushaski.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Burushaski/"
  def kaikki_language = "bsk"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "ام:noun" }
    assert_equal "mango", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "ur" && r.relation == "borrowed" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "برݸشسکݵ:name" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "en" && r.word == "Burushaski" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-bsk"]
    assert_equal Nabu::Adapters::WiktionaryBsk, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-23"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "bsk"
  end
end
