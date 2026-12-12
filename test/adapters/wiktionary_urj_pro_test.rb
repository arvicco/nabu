# frozen_string_literal: true

require "test_helper"

# Wiktionary-Proto-Uralic: the lang_code "urj-pro" split of kaikki's
# wiktextract extraction on the shared WiktionaryKaikki base. Trimmed-real
# fixture: 2 raw-dump records (mᴕnɜ- · ilma), selected by rule (README).
# Stored code urj-pro.
class WiktionaryUrjProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryUrjPro
  def kaikki_slug = "wiktionary-urj-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoUralic.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-Uralic/"
  def kaikki_language = "urj-pro"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss
    entry = kaikki_document.entries.find { |e| e.entry_id == "mᴕnɜ-:verb" }
    assert_equal "to say", entry.gloss
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "mᴕnɜ-:verb" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "syd-pro" && r.word == "*mån-" })
  end
end
