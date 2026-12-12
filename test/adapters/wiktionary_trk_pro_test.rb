# frozen_string_literal: true

require "test_helper"

# Wiktionary-Proto-Turkic: the lang_code "trk-pro" split of kaikki's
# wiktextract extraction on the shared WiktionaryKaikki base. Trimmed-real
# fixture: 2 raw-dump records (bēr- · sāgïr), selected by rule (README).
# Stored code trk-pro.
class WiktionaryTrkProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryTrkPro
  def kaikki_slug = "wiktionary-trk-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoTurkic.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-Turkic/"
  def kaikki_language = "trk-pro"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "sāgïr:noun" }
    assert_equal "glass (a drinking vessel for milk or wine)", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "fa-cls" && r.relation == "borrowed" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "bēr-:verb" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "cv" && r.word == "пар" })
  end
end
