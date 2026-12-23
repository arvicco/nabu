# frozen_string_literal: true

require "test_helper"

# Wiktionary-test_a_descendant_tree_mints_its_reflex: the lang_code "mhr" split
# of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (а · пӧрт), selected by rule
# (README). Stored code mhr.
class WiktionaryMhrTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryMhr
  def kaikki_slug = "wiktionary-mhr"
  def kaikki_filename = "kaikki.org-dictionary-EasternMari.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Eastern%20Mari/"
  def kaikki_language = "mhr"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "а:conj:1" }
    assert_equal "and, but (used to connect two phrases when there is a contrast between them)", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "ru" && r.relation == "borrowed" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "пӧрт:noun" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "cv" && r.word == "пӳрт" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-mhr"]
    assert_equal Nabu::Adapters::WiktionaryMhr, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-23"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "mhr"
  end
end
