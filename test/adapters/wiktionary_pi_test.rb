# frozen_string_literal: true

require "test_helper"

# Wiktionary-Pali: the lang_code "pi" split of kaikki's wiktextract extraction
# on the shared WiktionaryKaikki base. Trimmed-real fixture: 2 raw-dump
# records (nu · serin), selected by rule (README). Stored code pli.
class WiktionaryPiTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryPi
  def kaikki_slug = "wiktionary-pi"
  def kaikki_filename = "kaikki.org-dictionary-Pali.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Pali/"
  def kaikki_language = "pli"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "nu:particle" }
    assert_equal "then, now", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "sa" && r.relation == "derived" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "serin:adj" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "th" && r.word == "เสรี" })
  end
end
