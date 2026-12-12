# frozen_string_literal: true

require "test_helper"

# Wiktionary-Old Slovak: the lang_code "zlw-osk" split of kaikki's wiktextract
# extraction on the shared WiktionaryKaikki base. Trimmed-real fixture: 2
# raw-dump records (vek · rab), selected by rule (README). Stored code
# zlw-osk.
class WiktionaryZlwOskTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryZlwOsk
  def kaikki_slug = "wiktionary-zlw-osk"
  def kaikki_filename = "kaikki.org-dictionary-OldSlovak.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Old%20Slovak/"
  def kaikki_language = "zlw-osk"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "rab:noun" }
    assert_equal "slave", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "hu" && r.relation == "borrowed" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "vek:noun" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "sk" && r.word == "vek" })
  end
end
