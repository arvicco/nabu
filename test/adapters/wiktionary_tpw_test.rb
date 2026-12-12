# frozen_string_literal: true

require "test_helper"

# Wiktionary-Old Tupi: the lang_code "tpw" split of kaikki's wiktextract
# extraction on the shared WiktionaryKaikki base. Trimmed-real fixture: 2
# raw-dump records (y · me'eng), selected by rule (README). Stored code tpw.
class WiktionaryTpwTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryTpw
  def kaikki_slug = "wiktionary-tpw"
  def kaikki_filename = "kaikki.org-dictionary-OldTupi.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Old%20Tupi/"
  def kaikki_language = "tpw"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "y:noun:1" }
    assert_equal "water", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "tup-gua-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "me'eng:verb" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "yrl" && r.word == "meẽ" })
  end
end
