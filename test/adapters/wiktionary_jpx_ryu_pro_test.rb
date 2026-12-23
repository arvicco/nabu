# frozen_string_literal: true

require "test_helper"

# Wiktionary-test_a_descendant_tree_mints_its_reflex: the lang_code
# "jpx-ryu-pro" split of kaikki's wiktextract extraction on the shared
# WiktionaryKaikki base. Trimmed-real fixture: 2 raw-dump records (mezu · pito),
# selected by rule (README). Stored code jpx-ryu-pro.
class WiktionaryJpxRyuProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryJpxRyuPro
  def kaikki_slug = "wiktionary-jpx-ryu-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoRyukyuan.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-Ryukyuan/"
  def kaikki_language = "jpx-ryu-pro"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "mezu:noun" }
    assert_equal "water", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "jpx-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "pito:num:1" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "und" && r.word == "부데" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-jpx-ryu-pro"]
    assert_equal Nabu::Adapters::WiktionaryJpxRyuPro, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-23"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "jpx-ryu-pro"
  end
end
