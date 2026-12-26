# frozen_string_literal: true

require "test_helper"

# Wiktionary-Proto-Semitic: the lang_code "sem-pro"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (ʔarṣ́- · ʔanāku), selected by rule
# (README). Stored code sem-pro.
class WiktionarySemProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionarySemPro
  def kaikki_slug = "wiktionary-sem-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoSemitic.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-Semitic/"
  def kaikki_language = "sem-pro"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "ʔanāku:pron" }
    assert_equal "I (first-person singular personal pronoun)", entry.gloss
    etymons = entry.reflexes.select(&:etymon?)
    assert(etymons.any? { |r| r.lang_code == "afa-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "ʔarṣ́-:noun" }
    descendants = entry.reflexes.reject(&:etymon?)
    assert(descendants.any? { |r| r.lang_code == "akk" && r.word == "𒆠" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-sem-pro"]
    assert_equal Nabu::Adapters::WiktionarySemPro, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "sem-pro"
  end
end
