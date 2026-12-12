# frozen_string_literal: true

require "test_helper"

# Wiktionary-Old Saxon: the lang_code "osx" split of kaikki's wiktextract
# extraction on the shared WiktionaryKaikki base. Trimmed-real fixture: 2
# raw-dump records (word · the), selected by rule (README). Stored code osx.
class WiktionaryOsxTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryOsx
  def kaikki_slug = "wiktionary-osx"
  def kaikki_filename = "kaikki.org-dictionary-OldSaxon.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Old%20Saxon/"
  def kaikki_language = "osx"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "word:noun" }
    assert_equal "word", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "gmw-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "word:noun" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "gml" && r.word == "wort" })
  end
end
