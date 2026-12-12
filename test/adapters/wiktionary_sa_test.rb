# frozen_string_literal: true

require "test_helper"

# Wiktionary-Sanskrit: the lang_code "sa" split of kaikki's wiktextract
# extraction on the shared WiktionaryKaikki base. Trimmed-real fixture: 2
# raw-dump records (विश्व · आ), selected by rule (README). Stored code san.
class WiktionarySaTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionarySa
  def kaikki_slug = "wiktionary-sa"
  def kaikki_filename = "kaikki.org-dictionary-Sanskrit.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Sanskrit/"
  def kaikki_language = "san"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "विश्व:noun" }
    assert_equal "the whole world, universe (AV., etc.)", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "iir-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "विश्व:noun" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "pi" && r.word == "vissa" })
  end
end
