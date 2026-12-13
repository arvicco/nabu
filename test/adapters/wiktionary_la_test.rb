# frozen_string_literal: true

require "test_helper"

# Wiktionary-Latin: the lang_code "la" split of kaikki's wiktextract
# extraction on the shared WiktionaryKaikki base, with the family's
# form-of opt-in on. Trimmed-real fixture: 3 raw-dump records (euro, a
# record mixing a form-of sense and a lemma sense · the amicus noun · amici,
# a form-of-only record), selected by rule (README). Stored code lat.
class WiktionaryLaTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryLa
  def kaikki_slug = "wiktionary-la"
  def kaikki_filename = "kaikki.org-dictionary-Latin.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Latin/"
  def kaikki_language = "lat"
  # 3 records, the form-of-only amici skipped by rule.
  def kaikki_entry_count = 2

  def test_the_lemma_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "amicus:noun" }
    assert_equal "amicus", entry.headword_folded
    assert_equal "male friend", entry.gloss
    assert(entry.reflexes.any?(&:etymon?), "the etymology_templates edge")
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "it" && r.word == "amico" })
  end

  def test_the_shelf_opts_into_the_form_of_rule
    assert Nabu::Adapters::WiktionaryLa.skip_form_of_only?
  end

  def test_a_form_of_only_record_is_skipped_and_counted_by_rule
    assert_equal %w[euro:noun amicus:noun], kaikki_document.map(&:entry_id)
    skips = kaikki_adapter_class.new.discovery_skips(kaikki_fixtures)
    assert_equal 1, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
    assert_equal ["1 form-of-only records skipped by rule: inflected forms are answered by the lemma layer"],
                 skips.notes
  end

  def test_a_record_mixing_lemma_and_form_of_senses_is_kept_whole
    euro = kaikki_document.entries.find { |e| e.entry_id == "euro:noun" }
    assert_includes euro.body, "dative/ablative singular of eurus"
    assert_includes euro.body, "Euro (monetary unit)"
  end

  def test_the_registry_row_waits_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-la"]
    assert_equal Nabu::Adapters::WiktionaryLa, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-13"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "la"
  end
end
