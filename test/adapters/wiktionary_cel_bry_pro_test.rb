# frozen_string_literal: true

require "test_helper"

# Wiktionary-Proto-Brythonic: the lang_code "cel-bry-pro" split of kaikki's
# wiktextract extraction on the shared WiktionaryKaikki base. Trimmed-real
# fixture: 2 raw-dump records (gwölɨɣ · malɨd), selected by rule (README).
# Stored code cel-bry-pro.
class WiktionaryCelBryProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryCelBryPro
  def kaikki_slug = "wiktionary-cel-bry-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoBrythonic.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-Brythonic/"
  def kaikki_language = "cel-bry-pro"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "gwölɨɣ:noun" }
    assert_equal "bed", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "ine-pro" && r.relation == "derived" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "gwölɨɣ:noun" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "obt" && r.word == "gueli" })
  end
end
