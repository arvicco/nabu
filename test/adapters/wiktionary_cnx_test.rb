# frozen_string_literal: true

require "test_helper"

# Wiktionary-Middle Cornish: the lang_code "cnx" split of kaikki's wiktextract
# extraction on the shared WiktionaryKaikki base. Trimmed-real fixture: 2
# raw-dump records (ry · lym), selected by rule (README). Stored code cnx.
class WiktionaryCnxTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryCnx
  def kaikki_slug = "wiktionary-cnx"
  def kaikki_filename = "kaikki.org-dictionary-MiddleCornish.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Middle%20Cornish/"
  def kaikki_language = "cnx"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "ry:verb" }
    assert_equal "to give", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "cel-bry-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "lym:adj" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "kw" && r.word == "lymm" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-cnx"]
    assert_equal Nabu::Adapters::WiktionaryCnx, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "cnx"
  end
end
