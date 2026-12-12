# frozen_string_literal: true

require "test_helper"

# Wiktionary-Proto-Sami: the lang_code "smi-pro" split of kaikki's wiktextract
# extraction on the shared WiktionaryKaikki base. Trimmed-real fixture: 2
# raw-dump records (rāppēs · pëstētēk), selected by rule (README). Stored code
# smi-pro.
class WiktionarySmiProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionarySmiPro
  def kaikki_slug = "wiktionary-smi-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoSami.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-Sami/"
  def kaikki_language = "smi-pro"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "pëstētēk:verb" }
    assert_equal "to stick, to stab", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "urj-fpr-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "rāppēs:adj" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "se" && r.word == "ráhpis" })
  end
end
