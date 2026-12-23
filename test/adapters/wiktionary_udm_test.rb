# frozen_string_literal: true

require "test_helper"

# Wiktionary-test_a_descendant_tree_mints_its_reflex: the lang_code "udm" split
# of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (а · удмурт), selected by rule
# (README). Stored code udm.
class WiktionaryUdmTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryUdm
  def kaikki_slug = "wiktionary-udm"
  def kaikki_filename = "kaikki.org-dictionary-Udmurt.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Udmurt/"
  def kaikki_language = "udm"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "а:conj:2" }
    assert_equal "and, but, while", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "ru" && r.relation == "borrowed" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "удмурт:adj" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "ru" && r.word == "удму́рт" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-udm"]
    assert_equal Nabu::Adapters::WiktionaryUdm, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-23"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "udm"
  end
end
