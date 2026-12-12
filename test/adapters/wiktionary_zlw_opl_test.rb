# frozen_string_literal: true

require "test_helper"

# Wiktionary-Old Polish: the lang_code "zlw-opl" split of kaikki's wiktextract
# extraction on the shared WiktionaryKaikki base. Trimmed-real fixture: 2
# raw-dump records (on · więzienie), selected by rule (README). Stored code
# zlw-opl.
class WiktionaryZlwOplTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryZlwOpl
  def kaikki_slug = "wiktionary-zlw-opl"
  def kaikki_filename = "kaikki.org-dictionary-OldPolish.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Old%20Polish/"
  def kaikki_language = "zlw-opl"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "więzienie:noun:1" }
    assert_equal "captivity; custody; incarceration (state of not having freedom)", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "sla-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "on:pron" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "pl" && r.word == "on" })
  end
end
