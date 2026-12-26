# frozen_string_literal: true

require "test_helper"

# Wiktionary-Classical Quechua: the lang_code "qwc" split of kaikki's wiktextract
# extraction on the shared WiktionaryKaikki base. Trimmed-real fixture: 2
# raw-dump records (puma · inka), selected by rule (README). Stored code qwc.
class WiktionaryQwcTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryQwc
  def kaikki_slug = "wiktionary-qwc"
  def kaikki_filename = "kaikki.org-dictionary-ClassicalQuechua.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Classical%20Quechua/"
  def kaikki_language = "qwc"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "puma:noun" }
    assert_equal "puma, cougar, mountain lion (Puma concolor).", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "qwe-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "inka:noun" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "es" && r.word == "inca" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-qwc"]
    assert_equal Nabu::Adapters::WiktionaryQwc, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "qwc"
  end
end
