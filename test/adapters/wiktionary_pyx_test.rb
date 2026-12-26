# frozen_string_literal: true

require "test_helper"

# Wiktionary-Pyu: the lang_code "pyx" split of kaikki's wiktextract
# extraction on the shared WiktionaryKaikki base. Trimmed-real fixture: 2
# raw-dump records (ho · tå), selected by rule (README). Stored code pyx.
class WiktionaryPyxTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryPyx
  def kaikki_slug = "wiktionary-pyx"
  def kaikki_filename = "kaikki.org-dictionary-PyuMyanmar.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Pyu%20%28Myanmar%29/"
  def kaikki_language = "pyx"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "ho:num" }
    assert_equal "3 (three)", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "sit-pro" && r.relation == "inherited" })
  end

  def test_a_second_entry_reads_with_its_gloss
    entry = kaikki_document.entries.find { |e| e.entry_id == "tå:num" }
    assert_equal "1 (one)", entry.gloss
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-pyx"]
    assert_equal Nabu::Adapters::WiktionaryPyx, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "pyx"
  end
end
