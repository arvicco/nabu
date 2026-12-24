# frozen_string_literal: true

require "test_helper"

# Wiktionary-Central Mansi: the lang_code "mns-cen"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (э · мы), selected by rule
# (README). Stored code mns-cen.
class WiktionaryMnsCenTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryMnsCen
  def kaikki_slug = "wiktionary-mns-cen"
  def kaikki_filename = "kaikki.org-dictionary-CentralMansi.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Central%20Mansi/"
  def kaikki_language = "mns-cen"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "э:noun" }
    assert_equal "little river", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "mns-pro" && r.relation == "inherited" })
  end

  def test_the_second_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "мы:noun" }
    assert_equal "land", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "urj-pro" && r.relation == "inherited" })
  end

  def test_the_registry_row_waits_unwired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-mns-cen"]
    assert_equal Nabu::Adapters::WiktionaryMnsCen, entry.adapter_class
    refute entry.wired, "wired flips after the verified first sync"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "mns-cen"
  end
end
