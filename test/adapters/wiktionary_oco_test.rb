# frozen_string_literal: true

require "test_helper"

# Wiktionary-Old Cornish: the lang_code "oco" split of kaikki's wiktextract
# extraction on the shared WiktionaryKaikki base. Trimmed-real fixture: 2
# raw-dump records (pen · cos), selected by rule (README). Stored code oco.
class WiktionaryOcoTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryOco
  def kaikki_slug = "wiktionary-oco"
  def kaikki_filename = "kaikki.org-dictionary-OldCornish.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Old%20Cornish/"
  def kaikki_language = "oco"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "pen:noun" }
    assert_equal "head", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "cel-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "cos:noun" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "cnx" && r.word == "kez" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-oco"]
    assert_equal Nabu::Adapters::WiktionaryOco, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "oco"
  end
end
