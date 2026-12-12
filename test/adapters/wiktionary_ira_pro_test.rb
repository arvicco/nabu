# frozen_string_literal: true

require "test_helper"

# Wiktionary-Proto-Iranian: the lang_code "ira-pro" split of kaikki's
# wiktextract extraction on the shared WiktionaryKaikki base. Trimmed-real
# fixture: 2 raw-dump records (tŕ̥šnah · -ayHnah), selected by rule (README).
# Stored code ira-pro.
class WiktionaryIraProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryIraPro
  def kaikki_slug = "wiktionary-ira-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoIranian.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-Iranian/"
  def kaikki_language = "ira-pro"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "tŕ̥šnah:noun" }
    assert_equal "thirst", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "iir-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "tŕ̥šnah:noun" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "ae" && r.word == "𐬙𐬀𐬭𐬱𐬥𐬀" })
  end
end
