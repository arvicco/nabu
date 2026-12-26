# frozen_string_literal: true

require "test_helper"

# Wiktionary-Proto-Norse: the lang_code "gmq-pro"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (ᚺᛟᚱᚾᚨ · ᚷᚨᛊᛏᛁᛉ), selected by rule
# (README). Stored code gmq-pro.
class WiktionaryGmqProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryGmqPro
  def kaikki_slug = "wiktionary-gmq-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoNorse.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-Norse/"
  def kaikki_language = "gmq-pro"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "ᚺᛟᚱᚾᚨ:noun" }
    assert_equal "horn", entry.gloss
    etymons = entry.reflexes.select(&:etymon?)
    assert(etymons.any? { |r| r.lang_code == "gem-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "ᚺᛟᚱᚾᚨ:noun" }
    descendants = entry.reflexes.reject(&:etymon?)
    assert(descendants.any? { |r| r.lang_code == "non" && r.word == "horn" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-gmq-pro"]
    assert_equal Nabu::Adapters::WiktionaryGmqPro, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "gmq-pro"
  end
end
