# frozen_string_literal: true

require "test_helper"

# Wiktionary-test_a_descendant_tree_mints_its_reflex: the lang_code
# "urj-prm-pro" split of kaikki's wiktextract extraction on the shared
# WiktionaryKaikki base. Trimmed-real fixture: 2 raw-dump records (ku̇k · jug),
# selected by rule (README). Stored code urj-prm-pro.
class WiktionaryUrjPrmProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryUrjPrmPro
  def kaikki_slug = "wiktionary-urj-prm-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoPermic.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-Permic/"
  def kaikki_language = "urj-prm-pro"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "ku̇k:num" }
    assert_equal "two", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "urj-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "jug:noun" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "koi" && r.word == "юг" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-urj-prm-pro"]
    assert_equal Nabu::Adapters::WiktionaryUrjPrmPro, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-23"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "urj-prm-pro"
  end
end
