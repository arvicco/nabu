# frozen_string_literal: true

require "test_helper"

# Wiktionary-test_a_descendant_tree_mints_its_reflex: the lang_code "vot" split
# of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (luu · serve), selected by rule
# (README). Stored code vot.
class WiktionaryVotTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryVot
  def kaikki_slug = "wiktionary-vot"
  def kaikki_filename = "kaikki.org-dictionary-Votic.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Votic/"
  def kaikki_language = "vot"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "luu:noun" }
    assert_equal "bone", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "urj-fin-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "serve:noun" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "izh" && r.word == "servä" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-vot"]
    assert_equal Nabu::Adapters::WiktionaryVot, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-23"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "vot"
  end
end
