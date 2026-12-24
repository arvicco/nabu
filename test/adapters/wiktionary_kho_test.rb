# frozen_string_literal: true

require "test_helper"

# Wiktionary-Khotanese: the lang_code "kho"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (āmāca- · brāska-), selected by rule
# (README). Stored code kho.
class WiktionaryKhoTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryKho
  def kaikki_slug = "wiktionary-kho"
  def kaikki_filename = "kaikki.org-dictionary-Khotanese.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Khotanese/"
  def kaikki_language = "kho"
  def kaikki_entry_count = 2

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "āmāca-:noun" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "xto" && r.word == "amāc" })
  end

  def test_the_second_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "brāska-:noun" }
    assert_equal "question", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "ira-pro" && r.relation == "inherited" })
  end

  def test_the_registry_row_waits_unwired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-kho"]
    assert_equal Nabu::Adapters::WiktionaryKho, entry.adapter_class
    refute entry.wired, "wired flips after the verified first sync"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "kho"
  end
end
