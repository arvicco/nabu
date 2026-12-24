# frozen_string_literal: true

require "test_helper"

# Wiktionary-Parthian: the lang_code "xpr"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (𐭎𐭅𐭓𐭉𐭍 · 𐭍𐭓𐭉𐭎𐭇𐭅), selected by rule
# (README). Stored code xpr.
class WiktionaryXprTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryXpr
  def kaikki_slug = "wiktionary-xpr"
  def kaikki_filename = "kaikki.org-dictionary-Parthian.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Parthian/"
  def kaikki_language = "xpr"
  def kaikki_entry_count = 2

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "𐭎𐭅𐭓𐭉𐭍:name" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "grc" && r.word == "Σουρήνας" })
  end

  def test_a_descendant_tree_mints_its_reflex_too
    entry = kaikki_document.entries.find { |e| e.entry_id == "𐭍𐭓𐭉𐭎𐭇𐭅:name" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "grc" && r.word == "Ναρσῆς" })
  end

  def test_the_registry_row_waits_unwired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-xpr"]
    assert_equal Nabu::Adapters::WiktionaryXpr, entry.adapter_class
    refute entry.wired, "wired flips after the verified first sync"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "xpr"
  end
end
