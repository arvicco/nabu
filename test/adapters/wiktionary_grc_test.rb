# frozen_string_literal: true

require "test_helper"

# Wiktionary-Ancient Greek: the lang_code "grc" split of kaikki's wiktextract
# extraction on the shared WiktionaryKaikki base. Trimmed-real fixture: 2
# raw-dump records (πάθος · μήν), selected by rule (README). Stored code grc.
class WiktionaryGrcTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryGrc
  def kaikki_slug = "wiktionary-grc"
  def kaikki_filename = "kaikki.org-dictionary-AncientGreek.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Ancient%20Greek/"
  def kaikki_language = "grc"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "μήν:particle:2" }
    assert_equal "used to strengthen statements: verily, surely, truly, definitely", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "ine-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "πάθος:noun" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "en" && r.word == "pathos" })
  end
end
