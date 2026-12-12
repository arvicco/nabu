# frozen_string_literal: true

require "test_helper"

# Wiktionary-Proto-Japonic: the lang_code "jpx-pro" split of kaikki's
# wiktextract extraction on the shared WiktionaryKaikki base. Trimmed-real
# fixture: 2 raw-dump records (kati · ki-), selected by rule (README). Stored
# code jpx-pro.
class WiktionaryJpxProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryJpxPro
  def kaikki_slug = "wiktionary-jpx-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoJaponic.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-Japonic/"
  def kaikki_language = "jpx-pro"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss
    entry = kaikki_document.entries.find { |e| e.entry_id == "kati:noun" }
    assert_equal "walking", entry.gloss
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "kati:noun" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "ojp" && r.word == "かち" })
  end
end
