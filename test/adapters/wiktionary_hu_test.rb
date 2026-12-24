# frozen_string_literal: true

require "test_helper"

# Wiktionary-Hungarian: the lang_code "hu" split
# of kaikki's wiktextract extraction on the shared WiktionaryKaikki base,
# with the family's form-of opt-in on. Trimmed-real fixture: 3 raw-dump
# records (mi · bakter · mik, a form-of-only record), selected by rule
# (README). Stored code hun.
class WiktionaryHuTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryHu
  def kaikki_slug = "wiktionary-hu"
  def kaikki_filename = "kaikki.org-dictionary-Hungarian.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Hungarian/"
  def kaikki_language = "hun"
  # 3 records, the form-of-only mik skipped by rule.
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "mi:pron:1" }
    assert_equal "we", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "urj-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "bakter:noun" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "ro" && r.word == "boacter" })
  end

  def test_the_shelf_opts_into_the_form_of_rule
    assert Nabu::Adapters::WiktionaryHu.skip_form_of_only?
  end

  def test_a_form_of_only_record_is_skipped_and_counted_by_rule
    assert_equal %w[mi:pron:1 bakter:noun], kaikki_document.map(&:entry_id)
    skips = kaikki_adapter_class.new.discovery_skips(kaikki_fixtures)
    assert_equal 1, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
    assert_equal ["1 form-of-only records skipped by rule: inflected forms are answered by the lemma layer"],
                 skips.notes
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-hu"]
    assert_equal Nabu::Adapters::WiktionaryHu, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-23"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "hu"
  end
end
