# frozen_string_literal: true

require "test_helper"

# Wiktionary-Elymian: the lang_code "xly" split of kaikki's wiktextract
# extraction on the shared WiktionaryKaikki base. Trimmed-real fixture: 2
# raw-dump records (εμι · Τιτελαι), selected by rule (README). Stored code xly.
class WiktionaryXlyTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryXly
  def kaikki_slug = "wiktionary-xly"
  def kaikki_filename = "kaikki.org-dictionary-Elymian.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Elymian/"
  def kaikki_language = "xly"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "εμι:verb" }
    assert_equal "I am, first person singular present tense of the verb for 'be'", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "ine-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "Τιτελαι:name" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "grc" && r.word == "Τιττελος" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-xly"]
    assert_equal Nabu::Adapters::WiktionaryXly, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "xly"
  end
end
