# frozen_string_literal: true

require "test_helper"

# Wiktionary-Proto-Celtic: the lang_code "cel-pro" split of kaikki's
# wiktextract extraction on the shared WiktionaryKaikki base. Trimmed-real
# fixture: 2 raw-dump records (stagnom · kʷei), selected by rule (README).
# Stored code cel-pro.
class WiktionaryCelProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryCelPro
  def kaikki_slug = "wiktionary-cel-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoCeltic.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-Celtic/"
  def kaikki_language = "cel-pro"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "stagnom:noun" }
    assert_equal "tin", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "ine-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "stagnom:noun" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "cel-bry-pro" && r.word == "*staɨn" })
  end
end
