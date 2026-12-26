# frozen_string_literal: true

require "test_helper"

# Wiktionary-Okinawan: the lang_code "ryu" split of kaikki's wiktextract
# extraction on the shared WiktionaryKaikki base. Trimmed-real fixture: 2
# raw-dump records (馬 · 沖縄), selected by rule (README). Stored code ryu.
class WiktionaryRyuTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryRyu
  def kaikki_slug = "wiktionary-ryu"
  def kaikki_filename = "kaikki.org-dictionary-Okinawan.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Okinawan/"
  def kaikki_language = "ryu"
  def kaikki_entry_count = 2

  def test_the_horse_reads_with_its_gloss_and_proto_ryukyuan_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "馬:noun" }
    assert_equal "a horse", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "jpx-ryu-pro" && r.word == "*Mma" })
    assert_includes entry.body, "Liúqiú guăn yìyŭ"
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "沖縄:name" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "ja" && r.word == "うちなー" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-ryu"]
    assert_equal Nabu::Adapters::WiktionaryRyu, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "ryu"
  end
end
