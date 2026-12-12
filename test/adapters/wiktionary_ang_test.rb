# frozen_string_literal: true

require "test_helper"

# Wiktionary-Old English: the lang_code "ang" split of kaikki's wiktextract
# extraction on the shared WiktionaryKaikki base. Trimmed-real fixture: 2
# raw-dump records (word · word), selected by rule (README). Stored code ang.
class WiktionaryAngTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryAng
  def kaikki_slug = "wiktionary-ang"
  def kaikki_filename = "kaikki.org-dictionary-OldEnglish.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Old%20English/"
  def kaikki_language = "ang"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "word:noun:1" }
    assert_equal "word", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "gmw-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "word:noun:1" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "enm" && r.word == "word" })
  end
end
