# frozen_string_literal: true

require "test_helper"

# Wiktionary-Old High German: the lang_code "goh" split of kaikki's
# wiktextract extraction on the shared WiktionaryKaikki base. Trimmed-real
# fixture: 2 raw-dump records (ab · aband), selected by rule (README). Stored
# code goh.
class WiktionaryGohTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryGoh
  def kaikki_slug = "wiktionary-goh"
  def kaikki_filename = "kaikki.org-dictionary-OldHighGerman.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Old%20High%20German/"
  def kaikki_language = "goh"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "ab:prep" }
    assert_equal "of", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "gem-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "ab:prep" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "de" && r.word == "ab" })
  end
end
