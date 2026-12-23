# frozen_string_literal: true

require "test_helper"

# Wiktionary-test_a_descendant_tree_mints_its_reflex: the lang_code "poz-pro"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (zalan · (qa)lima), selected by rule
# (README). Stored code poz-pro.
class WiktionaryPozProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryPozPro
  def kaikki_slug = "wiktionary-poz-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoMalayoPolynesian.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-Malayo-Polynesian/"
  def kaikki_language = "poz-pro"
  def kaikki_entry_count = 2

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "zalan:noun" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "phi-pro" && r.word == "*dálan" })
  end

  def test_another_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "(qa)lima:noun" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "phi-pro" && r.word == "*qalima" })
  end

  def test_the_registry_row_waits_unwired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-poz-pro"]
    assert_equal Nabu::Adapters::WiktionaryPozPro, entry.adapter_class
    refute entry.wired, "wired flips after the verified first sync"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "poz-pro"
  end
end
