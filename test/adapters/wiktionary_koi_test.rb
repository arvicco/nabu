# frozen_string_literal: true

require "test_helper"

# Wiktionary-Komi-Permyak: the lang_code "koi"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (он · из), selected by rule
# (README). Stored code koi.
class WiktionaryKoiTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryKoi
  def kaikki_slug = "wiktionary-koi"
  def kaikki_filename = "kaikki.org-dictionary-KomiPermyak.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Komi-Permyak/"
  def kaikki_language = "koi"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "он:noun" }
    assert_equal "sleep", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "urj-prm-pro" && r.relation == "inherited" })
  end

  def test_the_second_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "из:noun" }
    assert_equal "stone", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "urj-prm-pro" && r.relation == "inherited" })
  end

  def test_the_registry_row_waits_unwired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-koi"]
    assert_equal Nabu::Adapters::WiktionaryKoi, entry.adapter_class
    refute entry.wired, "wired flips after the verified first sync"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "koi"
  end
end
