# frozen_string_literal: true

require "test_helper"

# Wiktionary-Old Persian: the lang_code "peo" split of kaikki's wiktextract
# extraction on the shared WiktionaryKaikki base. Trimmed-real fixture: 2
# raw-dump records (𐏀𐎴 · 𐏃𐎥𐎶𐎫𐎠𐎴), selected by rule (README). Stored code peo.
class WiktionaryPeoTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryPeo
  def kaikki_slug = "wiktionary-peo"
  def kaikki_filename = "kaikki.org-dictionary-OldPersian.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Old%20Persian/"
  def kaikki_language = "peo"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "𐏀𐎴:noun" }
    assert_equal "man", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "xme-old" && r.relation == "borrowed" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "𐏀𐎴:noun" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "pal" && r.word == "𐫉𐫗𐫃" })
  end
end
