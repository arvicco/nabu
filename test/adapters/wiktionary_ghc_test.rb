# frozen_string_literal: true

require "test_helper"

# Wiktionary-Classical Gaelic: the lang_code "ghc" split of kaikki's wiktextract
# extraction on the shared WiktionaryKaikki base. Trimmed-real fixture: 2
# raw-dump records (re · bidhgamhail), selected by rule (README). Stored code ghc.
class WiktionaryGhcTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryGhc
  def kaikki_slug = "wiktionary-ghc"
  def kaikki_filename = "kaikki.org-dictionary-ClassicalGaelic.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Classical%20Gaelic/"
  def kaikki_language = "ghc"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "re:prep" }
    assert_equal "to, toward", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "mga" && r.relation == "derived" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "bidhgamhail:adj" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "ga" && r.word == "bíogúil" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-ghc"]
    assert_equal Nabu::Adapters::WiktionaryGhc, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "ghc"
  end
end
