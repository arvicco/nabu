# frozen_string_literal: true

require "test_helper"

# Wiktionary-Old Czech: the lang_code "zlw-ocs" split of kaikki's wiktextract
# extraction on the shared WiktionaryKaikki base. Trimmed-real fixture: 2
# raw-dump records (on · aby), selected by rule (README). Stored code zlw-ocs.
class WiktionaryZlwOcsTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryZlwOcs
  def kaikki_slug = "wiktionary-zlw-ocs"
  def kaikki_filename = "kaikki.org-dictionary-OldCzech.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Old%20Czech/"
  def kaikki_language = "zlw-ocs"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "on:pron" }
    assert_equal "alternative form of onen", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "sla-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "aby:conj" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "cs" && r.word == "aby" })
  end
end
