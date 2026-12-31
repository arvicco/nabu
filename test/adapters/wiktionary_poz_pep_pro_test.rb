# frozen_string_literal: true

require "test_helper"

# Wiktionary-Proto-Eastern Polynesian: the lang_code "poz-pep-pro"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (wai · aka), selected by rule
# (README). Stored code poz-pep-pro.
class WiktionaryPozPepProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryPozPepPro
  def kaikki_slug = "wiktionary-poz-pep-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoEasternPolynesian.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-Eastern%20Polynesian/"
  def kaikki_language = "poz-pep-pro"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "wai:noun" }
    assert_equal "water (clear liquid H₂O)", entry.gloss
    etymons = entry.reflexes.select(&:etymon?)
    assert(etymons.any? { |r| r.lang_code == "poz-pnp-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "aka:noun" }
    descendants = entry.reflexes.reject(&:etymon?)
    assert(descendants.any? { |r| r.lang_code == "haw" && r.word == "aʻa" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-poz-pep-pro"]
    assert_equal Nabu::Adapters::WiktionaryPozPepPro, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-30"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "poz-pep-pro"
  end

  def test_the_stored_code_reaches_its_reconstructed_stage
    lects = Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects"))
    assert_equal "poz-pep:pro", lects.resolve("poz-pep-pro"), "the universal codemap row"
    assert lects.reconstructed?("poz-pep:pro")
  end
end
