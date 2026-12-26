# frozen_string_literal: true

require "test_helper"

# Wiktionary-Moabite: the lang_code "obm" split of kaikki's wiktextract
# extraction on the shared WiktionaryKaikki base. Trimmed-real fixture: 2
# raw-dump records (𐤀𐤁 · 𐤊𐤌𐤔), selected by rule (README). Stored code obm.
class WiktionaryObmTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryObm
  def kaikki_slug = "wiktionary-obm"
  def kaikki_filename = "kaikki.org-dictionary-Moabite.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Moabite/"
  def kaikki_language = "obm"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "𐤀𐤁:noun" }
    assert_equal "father", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "sem-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "𐤊𐤌𐤔:name" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "he" && r.word == "כְּמוֹשׁ" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-obm"]
    assert_equal Nabu::Adapters::WiktionaryObm, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "obm"
  end
end
