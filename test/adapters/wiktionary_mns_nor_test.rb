# frozen_string_literal: true

require "test_helper"

# Wiktionary-test_a_descendant_tree_mints_its_reflex: the lang_code "mns-nor"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (кит · ма̄хар), selected by rule
# (README). Stored code mns-nor.
class WiktionaryMnsNorTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryMnsNor
  def kaikki_slug = "wiktionary-mns-nor"
  def kaikki_filename = "kaikki.org-dictionary-NorthernMansi.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Northern%20Mansi/"
  def kaikki_language = "mns-nor"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "кит:num" }
    assert_equal "two (only as counter)", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "urj-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "ма̄хар:noun" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "ru" && r.word == "ма́монт" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-mns-nor"]
    assert_equal Nabu::Adapters::WiktionaryMnsNor, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-23"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "mns-nor"
  end
end
