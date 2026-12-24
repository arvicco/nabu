# frozen_string_literal: true

require "test_helper"

# Wiktionary-Sogdian: the lang_code "sog"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (ܐܘܢܓܠܝܘܢ · 𐼱𐼲𐼾𐼰𐼴𐽀), selected by rule
# (README). Stored code sog.
class WiktionarySogTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionarySog
  def kaikki_slug = "wiktionary-sog"
  def kaikki_filename = "kaikki.org-dictionary-Sogdian.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Sogdian/"
  def kaikki_language = "sog"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "ܐܘܢܓܠܝܘܢ:noun" }
    assert_equal "gospel", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "syc" && r.relation == "borrowed" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "𐼱𐼲𐼾𐼰𐼴𐽀:noun" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "fa-ear" && r.word == "ڤغپور" })
  end

  def test_the_registry_row_waits_unwired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-sog"]
    assert_equal Nabu::Adapters::WiktionarySog, entry.adapter_class
    refute entry.wired, "wired flips after the verified first sync"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "sog"
  end
end
