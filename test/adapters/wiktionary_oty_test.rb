# frozen_string_literal: true

require "test_helper"

# Wiktionary-Old Tamil: the lang_code "oty" split of kaikki's wiktextract
# extraction on the shared WiktionaryKaikki base. Trimmed-real fixture: 2
# raw-dump records (𑀧𑁳𑀡𑁆𑀝𑀺𑀭𑁆 · 𑀆), selected by rule (README). Stored code oty.
class WiktionaryOtyTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryOty
  def kaikki_slug = "wiktionary-oty"
  def kaikki_filename = "kaikki.org-dictionary-OldTamil.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Old%20Tamil/"
  def kaikki_language = "oty"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "𑀧𑁳𑀡𑁆𑀝𑀺𑀭𑁆:noun" }
    assert_equal "women", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "dra-pro" && r.relation == "derived" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "𑀆:noun" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "ml" && r.word == "ആ" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-oty"]
    assert_equal Nabu::Adapters::WiktionaryOty, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "oty"
  end
end
