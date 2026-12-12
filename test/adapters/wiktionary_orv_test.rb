# frozen_string_literal: true

require "test_helper"

# Wiktionary-Old East Slavic: the lang_code "orv" split of kaikki's
# wiktextract extraction on the shared WiktionaryKaikki base. Trimmed-real
# fixture: 2 raw-dump records (собака · туча), selected by rule (README).
# Stored code orv.
class WiktionaryOrvTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryOrv
  def kaikki_slug = "wiktionary-orv"
  def kaikki_filename = "kaikki.org-dictionary-OldEastSlavic.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Old%20East%20Slavic/"
  def kaikki_language = "orv"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "собака:noun" }
    assert_equal "dog", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "sla-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "собака:noun" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "zle-ort" && r.word == "соба́ка" })
  end
end
