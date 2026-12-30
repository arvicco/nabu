# frozen_string_literal: true

require "test_helper"

# Wiktionary-Proto-Atayalic: the lang_code "map-ata-pro"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (qabu-lid · səpat), selected by rule
# (README). Stored code map-ata-pro.
class WiktionaryMapAtaProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryMapAtaPro
  def kaikki_slug = "wiktionary-map-ata-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoAtayalic.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-Atayalic/"
  def kaikki_language = "map-ata-pro"
  def kaikki_entry_count = 2

  # The split carries no typed etymon: the entry reads with its gloss.
  def test_a_known_entry_reads_with_its_gloss
    entry = kaikki_document.entries.find { |e| e.entry_id == "qabu-lid:noun" }
    assert_equal "ashes (solid remains of a fire)", entry.gloss
    assert_empty entry.reflexes.select(&:etymon?)
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "səpat:num" }
    descendants = entry.reflexes.reject(&:etymon?)
    assert(descendants.any? { |r| r.lang_code == "trv" && r.word == "spat" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-map-ata-pro"]
    assert_equal Nabu::Adapters::WiktionaryMapAtaPro, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-30"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "map-ata-pro"
  end

  def test_the_stored_code_reaches_its_reconstructed_stage
    lects = Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects"))
    assert_equal "map-ata:pro", lects.resolve("map-ata-pro"), "the universal codemap row"
    assert lects.reconstructed?("map-ata:pro")
  end
end
