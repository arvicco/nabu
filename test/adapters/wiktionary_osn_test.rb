# frozen_string_literal: true

require "test_helper"

# Wiktionary-Old Sundanese: the lang_code "osn" split of kaikki's wiktextract
# extraction on the shared WiktionaryKaikki base. Trimmed-real fixture: 2
# raw-dump records (bwana · bulan), selected by rule (README). Stored code osn.
class WiktionaryOsnTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryOsn
  def kaikki_slug = "wiktionary-osn"
  def kaikki_filename = "kaikki.org-dictionary-OldSundanese.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Old%20Sundanese/"
  def kaikki_language = "osn"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "bwana:noun" }
    assert_equal "the world", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "sa" && r.relation == "derived" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "bulan:noun" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "su" && r.word == "bulan" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-osn"]
    assert_equal Nabu::Adapters::WiktionaryOsn, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "osn"
  end
end
