# frozen_string_literal: true

require "test_helper"

# Wiktionary-Old Burmese: the lang_code "obr" split of kaikki's wiktextract
# extraction on the shared WiktionaryKaikki base. Trimmed-real fixture: 2
# raw-dump records (ရျက် · မိယဟ်), selected by rule (README). Stored code obr.
class WiktionaryObrTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryObr
  def kaikki_slug = "wiktionary-obr"
  def kaikki_filename = "kaikki.org-dictionary-OldBurmese.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Old%20Burmese/"
  def kaikki_language = "obr"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "ရျက်:noun" }
    assert_equal "day; all day", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "sit-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "မိယဟ်:noun" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "my" && r.word == "မယား" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-obr"]
    assert_equal Nabu::Adapters::WiktionaryObr, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "obr"
  end
end
