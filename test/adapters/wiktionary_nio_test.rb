# frozen_string_literal: true

require "test_helper"

# Wiktionary-Nganasan: the lang_code "nio"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (А · сыр), selected by rule
# (README). Stored code nio.
class WiktionaryNioTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryNio
  def kaikki_slug = "wiktionary-nio"
  def kaikki_filename = "kaikki.org-dictionary-Nganasan.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Nganasan/"
  def kaikki_language = "nio"
  def kaikki_entry_count = 2

  def test_the_first_entry_reads_with_its_gloss
    entry = kaikki_document.entries.find { |e| e.entry_id == "А:character" }
    assert_equal "The first letter of the Nganasan alphabet, written in the Cyrillic script.", entry.gloss
    assert_equal "nio", entry.language
  end

  def test_the_second_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "сыр:noun" }
    assert_equal "ice", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "syd-pro" && r.relation == "inherited" })
  end

  def test_the_registry_row_waits_unwired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-nio"]
    assert_equal Nabu::Adapters::WiktionaryNio, entry.adapter_class
    refute entry.wired, "wired flips after the verified first sync"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "nio"
  end
end
