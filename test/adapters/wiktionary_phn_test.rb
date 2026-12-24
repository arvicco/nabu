# frozen_string_literal: true

require "test_helper"

# Wiktionary-Phoenician: the lang_code "phn"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (𐤀 · 𐤀𐤁), selected by rule
# (README). Stored code phn.
class WiktionaryPhnTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryPhn
  def kaikki_slug = "wiktionary-phn"
  def kaikki_filename = "kaikki.org-dictionary-Phoenician.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Phoenician/"
  def kaikki_language = "phn"
  def kaikki_entry_count = 2

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "𐤀:character" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "grc" && r.word == "Α" })
  end

  def test_a_descendant_tree_mints_its_reflex_too
    entry = kaikki_document.entries.find { |e| e.entry_id == "𐤀𐤁:prep:1" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "xpu" && r.word == "𐤁" })
  end

  def test_the_registry_row_waits_unwired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-phn"]
    assert_equal Nabu::Adapters::WiktionaryPhn, entry.adapter_class
    refute entry.wired, "wired flips after the verified first sync"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "phn"
  end
end
