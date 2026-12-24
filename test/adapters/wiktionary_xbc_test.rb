# frozen_string_literal: true

require "test_helper"

# Wiktionary-Bactrian: the lang_code "xbc"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (λογδο · χοαδηο), selected by rule
# (README). Stored code xbc.
class WiktionaryXbcTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryXbc
  def kaikki_slug = "wiktionary-xbc"
  def kaikki_filename = "kaikki.org-dictionary-Bactrian.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Bactrian/"
  def kaikki_language = "xbc"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "λογδο:noun" }
    assert_equal "daughter", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "ira-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "χοαδηο:noun" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "xpr" && r.word == "𐭄𐭕𐭉𐭅" })
  end

  def test_the_registry_row_waits_unwired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-xbc"]
    assert_equal Nabu::Adapters::WiktionaryXbc, entry.adapter_class
    refute entry.wired, "wired flips after the verified first sync"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "xbc"
  end
end
