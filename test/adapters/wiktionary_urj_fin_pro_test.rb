# frozen_string_literal: true

require "test_helper"

# Wiktionary-Proto-Finnic: the lang_code "urj-fin-pro" split of kaikki's
# wiktextract extraction on the shared WiktionaryKaikki base. Trimmed-real
# fixture: 2 raw-dump records (marja · matala), selected by rule (README).
# Stored code urj-fin-pro.
class WiktionaryUrjFinProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryUrjFinPro
  def kaikki_slug = "wiktionary-urj-fin-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoFinnic.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-Finnic/"
  def kaikki_language = "urj-fin-pro"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "marja:noun" }
    assert_equal "berry", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "urj-fpr-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "marja:noun" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "et" && r.word == "mari" })
  end
end
