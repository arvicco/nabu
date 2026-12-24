# frozen_string_literal: true

require "test_helper"

# Wiktionary-Classical Mandaic: the lang_code "myz"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (ࡊࡀࡄࡍࡀ · ࡕࡋࡀࡕࡀ), selected by rule
# (README). Stored code myz.
class WiktionaryMyzTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryMyz
  def kaikki_slug = "wiktionary-myz"
  def kaikki_filename = "kaikki.org-dictionary-ClassicalMandaic.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Classical%20Mandaic/"
  def kaikki_language = "myz"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "ࡊࡀࡄࡍࡀ:noun" }
    assert_equal "A Jewish priest, cohen", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "arc" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "ࡕࡋࡀࡕࡀ:num" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "mid" && r.word == "ࡊࡋࡀࡕ࡙ࡀ" })
  end

  def test_the_registry_row_waits_unwired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-myz"]
    assert_equal Nabu::Adapters::WiktionaryMyz, entry.adapter_class
    refute entry.wired, "wired flips after the verified first sync"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "myz"
  end
end
