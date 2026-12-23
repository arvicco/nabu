# frozen_string_literal: true

require "test_helper"

# Wiktionary-test_the_second_entry_reads_with_its_gloss: the lang_code "xpm"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (ab · kun), selected by rule
# (README). Stored code xpm.
class WiktionaryXpmTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryXpm
  def kaikki_slug = "wiktionary-xpm"
  def kaikki_filename = "kaikki.org-dictionary-Pumpokol.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Pumpokol/"
  def kaikki_language = "xpm"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "ab:noun" }
    assert_equal "father", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "qfa-yen-pro" && r.relation == "inherited" })
  end

  def test_the_second_entry_reads_with_its_gloss
    entry = kaikki_document.entries.find { |e| e.entry_id == "kun:noun" }
    assert_equal "wolverine", entry.gloss
    assert_equal "xpm", entry.language
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-xpm"]
    assert_equal Nabu::Adapters::WiktionaryXpm, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-23"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "xpm"
  end
end
