# frozen_string_literal: true

require "test_helper"

# Wiktionary-Proto-Sabaki: the lang_code "bnt-sab-pro"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (ambila · -i̧le), selected by rule
# (README). Stored code bnt-sab-pro.
class WiktionaryBntSabProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryBntSabPro
  def kaikki_slug = "wiktionary-bnt-sab-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoSabaki.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-Sabaki/"
  def kaikki_language = "bnt-sab-pro"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss
    entry = kaikki_document.entries.find { |e| e.entry_id == "ambila:verb" }
    assert_equal "applicative of *-amba: to tell, to speak to", entry.gloss
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "ambila:verb" }
    descendants = entry.reflexes.reject(&:etymon?)
    assert(descendants.any? { |r| r.lang_code == "mlk" && r.word == "-ambila" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-bnt-sab-pro"]
    assert_equal Nabu::Adapters::WiktionaryBntSabPro, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "bnt-sab-pro"
  end

  def test_the_stored_code_reaches_its_reconstructed_stage
    lects = Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects"))
    assert_equal "bnt-sab:pro", lects.resolve("bnt-sab-pro"), "the universal codemap row"
    assert lects.reconstructed?("bnt-sab:pro")
  end
end
