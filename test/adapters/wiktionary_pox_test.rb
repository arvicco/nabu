# frozen_string_literal: true

require "test_helper"

# Wiktionary-Polabian: the lang_code "pox"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (man · sjot), selected by rule
# (README). Stored code pox.
class WiktionaryPoxTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryPox
  def kaikki_slug = "wiktionary-pox"
  def kaikki_filename = "kaikki.org-dictionary-Polabian.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Polabian/"
  def kaikki_language = "pox"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "man:conj" }
    assert_equal "but", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "gml" && r.relation == "borrowed" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "sjot:noun" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "de" && r.word == "Schwedt" })
  end

  def test_the_registry_row_waits_unwired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-pox"]
    assert_equal Nabu::Adapters::WiktionaryPox, entry.adapter_class
    refute entry.wired, "wired flips after the verified first sync"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "pox"
  end
end
