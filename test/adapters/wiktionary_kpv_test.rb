# frozen_string_literal: true

require "test_helper"

# Wiktionary-test_a_descendant_tree_mints_its_reflex: the lang_code "kpv" split
# of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (и · Сыктывкар), selected by rule
# (README). Stored code kpv.
class WiktionaryKpvTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryKpv
  def kaikki_slug = "wiktionary-kpv"
  def kaikki_filename = "kaikki.org-dictionary-KomiZyrian.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Komi-Zyrian/"
  def kaikki_language = "kpv"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "и:conj" }
    assert_equal "and", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "ru" && r.relation == "borrowed" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "Сыктывкар:name" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "ru" && r.word == "Сыктывка́р" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-kpv"]
    assert_equal Nabu::Adapters::WiktionaryKpv, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-23"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "kpv"
  end
end
