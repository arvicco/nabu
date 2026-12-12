# frozen_string_literal: true

require "test_helper"

# Wiktionary-Scottish Gaelic: the lang_code "gd" split of kaikki's wiktextract
# extraction on the shared WiktionaryKaikki base. Trimmed-real fixture: 2
# raw-dump records (cat · taghairm), selected by rule (README). Stored code
# gla.
class WiktionaryGdTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryGd
  def kaikki_slug = "wiktionary-gd"
  def kaikki_filename = "kaikki.org-dictionary-ScottishGaelic.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Scottish%20Gaelic/"
  def kaikki_language = "gla"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "cat:noun" }
    assert_equal "cat (Felis catus)", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "sga" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "taghairm:noun" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "en" && r.word == "taghairm" })
  end
end
