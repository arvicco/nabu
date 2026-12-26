# frozen_string_literal: true

require "test_helper"

# Wiktionary-Proto-Austroasiatic: the lang_code "aav-pro"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (briːʔ · briːʔ), selected by rule
# (README). Stored code aav-pro.
class WiktionaryAavProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryAavPro
  def kaikki_slug = "wiktionary-aav-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoAustroasiatic.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-Austroasiatic/"
  def kaikki_language = "aav-pro"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss
    entry = kaikki_document.entries.find { |e| e.entry_id == "briːʔ:noun:1" }
    assert_equal "sky", entry.gloss
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "briːʔ:noun:1" }
    descendants = entry.reflexes.reject(&:etymon?)
    assert(descendants.any? { |r| r.lang_code == "mkh-kat-pro" && r.word == "*brii" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-aav-pro"]
    assert_equal Nabu::Adapters::WiktionaryAavPro, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "aav-pro"
  end
end
