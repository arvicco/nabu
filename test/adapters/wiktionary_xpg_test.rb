# frozen_string_literal: true

require "test_helper"

# Wiktionary-Phrygian: the lang_code "xpg" split of kaikki's wiktextract
# extraction on the shared WiktionaryKaikki base. Trimmed-real fixture: 3
# raw-dump records (ad · ματαρ · Μιδας), two selected by rule, ματαρ for its
# romanization (README). Stored code xpg.
class WiktionaryXpgTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryXpg
  def kaikki_slug = "wiktionary-xpg"
  def kaikki_filename = "kaikki.org-dictionary-Phrygian.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Phrygian/"
  def kaikki_language = "xpg"
  def kaikki_entry_count = 3

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "ad:prep" }
    assert_equal "to, at, by", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "ine-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "Μιδας:name" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "grc" && r.word == "Μίδας" })
  end

  # The Greek-letter headword keeps its spelling; Wiktionary's own
  # romanization rides as the entry's lookup key (define matar).
  def test_a_greek_letter_headword_carries_its_romanization
    entry = kaikki_document.entries.find { |e| e.entry_id == "ματαρ:noun" }
    assert_equal "ματαρ", entry.headword
    assert_equal "mother", entry.gloss
    assert_equal({ "romanization" => ["matar"] }, entry.annotations)
  end

  # A Latin-letter headword whose romanization is itself adds no key.
  def test_a_latin_letter_headword_carries_no_romanization
    assert_empty kaikki_document.entries.find { |e| e.entry_id == "ad:prep" }.annotations
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-xpg"]
    assert_equal Nabu::Adapters::WiktionaryXpg, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "xpg"
  end
end
