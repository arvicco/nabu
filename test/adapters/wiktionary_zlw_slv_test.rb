# frozen_string_literal: true

require "test_helper"

# Wiktionary-Slovincian: the lang_code "zlw-slv"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (-y · -é), selected by rule
# (README). Stored code zlw-slv.
class WiktionaryZlwSlvTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryZlwSlv
  def kaikki_slug = "wiktionary-zlw-slv"
  def kaikki_filename = "kaikki.org-dictionary-Slovincian.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Slovincian/"
  def kaikki_language = "zlw-slv"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "-y:suffix" }
    assert_equal "forms adjectives", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "sla-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "-é:suffix" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "zlw-slv" && r.word == "-ê" })
  end

  def test_the_registry_row_waits_unwired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-zlw-slv"]
    assert_equal Nabu::Adapters::WiktionaryZlwSlv, entry.adapter_class
    refute entry.wired, "wired flips after the verified first sync"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "zlw-slv"
  end
end
