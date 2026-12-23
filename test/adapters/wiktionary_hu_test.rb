# frozen_string_literal: true

require "test_helper"

# Wiktionary-test_a_descendant_tree_mints_its_reflex: the lang_code "hu" split
# of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (mi · bakter), selected by rule
# (README). Stored code hun.
class WiktionaryHuTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryHu
  def kaikki_slug = "wiktionary-hu"
  def kaikki_filename = "kaikki.org-dictionary-Hungarian.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Hungarian/"
  def kaikki_language = "hun"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "mi:pron:1" }
    assert_equal "we", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "urj-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "bakter:noun" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "ro" && r.word == "boacter" })
  end

  def test_the_registry_row_waits_unwired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-hu"]
    assert_equal Nabu::Adapters::WiktionaryHu, entry.adapter_class
    refute entry.wired, "wired flips after the verified first sync"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "hu"
  end
end
