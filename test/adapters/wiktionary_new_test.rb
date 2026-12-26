# frozen_string_literal: true

require "test_helper"

# Wiktionary-Newar: the lang_code "new" split of kaikki's wiktextract
# extraction on the shared WiktionaryKaikki base. Trimmed-real fixture: 2
# raw-dump records (अं · ङ), selected by rule (README). Stored code new.
class WiktionaryNewTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryNew
  def kaikki_slug = "wiktionary-new"
  def kaikki_filename = "kaikki.org-dictionary-Newar.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Newar/"
  def kaikki_language = "new"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "ङ:noun" }
    assert_equal "fish", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "sit-pro" && r.relation == "derived" })
  end

  def test_a_second_entry_reads_with_its_gloss
    entry = kaikki_document.entries.find { |e| e.entry_id == "अं:noun" }
    assert_equal "mango", entry.gloss
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-new"]
    assert_equal Nabu::Adapters::WiktionaryNew, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "new"
  end
end
