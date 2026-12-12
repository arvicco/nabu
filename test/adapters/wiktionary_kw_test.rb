# frozen_string_literal: true

require "test_helper"

# Wiktionary-Cornish: the lang_code "kw" split of kaikki's wiktextract
# extraction on the shared WiktionaryKaikki base. Trimmed-real fixture: 2
# raw-dump records (pies · gwragh), selected by rule (README). Stored code
# cor.
class WiktionaryKwTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryKw
  def kaikki_slug = "wiktionary-kw"
  def kaikki_filename = "kaikki.org-dictionary-Cornish.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Cornish/"
  def kaikki_language = "cor"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "pies:noun" }
    assert_equal "magpies", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "enm" && r.relation == "derived" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "gwragh:noun" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "en" && r.word == "wrasse" })
  end
end
