# frozen_string_literal: true

require "test_helper"

# Wiktionary-Manx: the lang_code "gv" split of kaikki's wiktextract extraction
# on the shared WiktionaryKaikki base. Trimmed-real fixture: 2 raw-dump
# records (A · fa), selected by rule (README). Stored code glv.
class WiktionaryGvTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryGv
  def kaikki_slug = "wiktionary-gv"
  def kaikki_filename = "kaikki.org-dictionary-Manx.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Manx/"
  def kaikki_language = "glv"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "fa:noun" }
    assert_equal "reason, cause", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "sga" && r.relation == "inherited" })
  end
end
