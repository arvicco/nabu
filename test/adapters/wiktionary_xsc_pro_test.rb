# frozen_string_literal: true

require "test_helper"

# Wiktionary-Proto-Scythian: the lang_code "xsc-pro"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (axšēni · axšēni), selected by rule
# (README). Stored code xsc-pro.
class WiktionaryXscProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryXscPro
  def kaikki_slug = "wiktionary-xsc-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoScythian.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-Scythian/"
  def kaikki_language = "xsc-pro"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "axšēni:adj:1" }
    assert_equal "blue-gray", entry.gloss
    etymons = entry.reflexes.select(&:etymon?)
    assert(etymons.any? { |r| r.lang_code == "ira-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "axšēni:noun:2" }
    descendants = entry.reflexes.reject(&:etymon?)
    assert(descendants.any? { |r| r.lang_code == "xsc-sar-pro" && r.word == "*axšēniya" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-xsc-pro"]
    assert_equal Nabu::Adapters::WiktionaryXscPro, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-30"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "xsc-pro"
  end

  def test_the_stored_code_reaches_its_reconstructed_stage
    lects = Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects"))
    assert_equal "xsc:pro", lects.resolve("xsc-pro"), "the universal codemap row"
    assert lects.reconstructed?("xsc:pro")
  end
end
