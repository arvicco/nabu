# frozen_string_literal: true

require "test_helper"

# Wiktionary-Livvi: the lang_code "olo"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (luu · nygöi), selected by rule
# (README). Stored code olo.
class WiktionaryOloTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryOlo
  def kaikki_slug = "wiktionary-olo"
  def kaikki_filename = "kaikki.org-dictionary-Livvi.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Livvi/"
  def kaikki_language = "olo"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "luu:noun" }
    assert_equal "bone", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "urj-fin-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "nygöi:adv" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "krl" && r.word == "nyköiskarjalaini" })
  end

  def test_the_registry_row_waits_unwired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-olo"]
    assert_equal Nabu::Adapters::WiktionaryOlo, entry.adapter_class
    refute entry.wired, "wired flips after the verified first sync"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "olo"
  end
end
