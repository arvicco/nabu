# frozen_string_literal: true

require "test_helper"

# Wiktionary-Latin: the lang_code "la" split of kaikki's wiktextract
# extraction on the shared WiktionaryKaikki base. Trimmed-real fixture: 2
# raw-dump records (amicus noun · amici, a form-of record), selected by
# rule (README). Stored code lat.
class WiktionaryLaTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryLa
  def kaikki_slug = "wiktionary-la"
  def kaikki_filename = "kaikki.org-dictionary-Latin.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Latin/"
  def kaikki_language = "lat"
  def kaikki_entry_count = 2

  def test_the_lemma_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "amicus:noun" }
    assert_equal "amicus", entry.headword_folded
    assert_equal "male friend", entry.gloss
    assert(entry.reflexes.any?(&:etymon?), "the etymology_templates edge")
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "it" && r.word == "amico" })
  end

  # The family rule: a form-of record is an entry like any other — Latin's
  # 838,821 of 893,463 records ride this path.
  def test_a_form_of_record_is_kept_as_its_own_entry
    entry = kaikki_document.entries.find { |e| e.entry_id == "amici:noun" }
    assert_equal "inflection of amīcus", entry.gloss
    assert_equal "lat", entry.language
  end

  def test_the_registry_row_waits_unwired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-la"]
    assert_equal Nabu::Adapters::WiktionaryLa, entry.adapter_class
    refute entry.wired, "wired flips after the verified first sync"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "la"
  end
end
