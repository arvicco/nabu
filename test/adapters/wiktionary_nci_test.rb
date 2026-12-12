# frozen_string_literal: true

require "test_helper"

# Wiktionary-Classical Nahuatl: the lang_code "nci" split of kaikki's
# wiktextract extraction on the shared WiktionaryKaikki base. Trimmed-real
# fixture: 2 raw-dump records (Portugal · chichi), selected by rule (README).
# Stored code nci.
class WiktionaryNciTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryNci
  def kaikki_slug = "wiktionary-nci"
  def kaikki_filename = "kaikki.org-dictionary-ClassicalNahuatl.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Classical%20Nahuatl/"
  def kaikki_language = "nci"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "Portugal:name" }
    assert_equal "Portugal (a country in Southern Europe, on the Iberian Peninsula)", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "es" && r.relation == "borrowed" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "chichi:noun:1" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "es" && r.word == "chichi" })
  end
end
