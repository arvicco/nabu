# frozen_string_literal: true

require "test_helper"

# Wiktionary-Old Nubian: the lang_code "onw" split of kaikki's wiktextract
# extraction on the shared WiktionaryKaikki base. Trimmed-real fixture: 2
# raw-dump records (én · ⲁⲙⲁⲛ-), selected by rule (README). Stored code onw.
class WiktionaryOnwTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryOnw
  def kaikki_slug = "wiktionary-onw"
  def kaikki_filename = "kaikki.org-dictionary-OldNubian.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Old%20Nubian/"
  def kaikki_language = "onw"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "én:noun" }
    assert_equal "mother", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "nub-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "ⲁⲙⲁⲛ-:noun" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "fia" && r.word == "ámán" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-onw"]
    assert_equal Nabu::Adapters::WiktionaryOnw, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "onw"
  end
end
