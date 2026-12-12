# frozen_string_literal: true

require "test_helper"

# Wiktionary-Old Dutch: the lang_code "odt" split of kaikki's wiktextract
# extraction on the shared WiktionaryKaikki base. Trimmed-real fixture: 2
# raw-dump records (craft · nu), selected by rule (README). Stored code odt.
class WiktionaryOdtTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryOdt
  def kaikki_slug = "wiktionary-odt"
  def kaikki_filename = "kaikki.org-dictionary-OldDutch.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Old%20Dutch/"
  def kaikki_language = "odt"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "craft:noun" }
    assert_equal "strength, power, force", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "gmw-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "craft:noun" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "dum" && r.word == "cracht" })
  end
end
