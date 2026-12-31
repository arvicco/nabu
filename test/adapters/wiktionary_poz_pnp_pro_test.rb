# frozen_string_literal: true

require "test_helper"

# Wiktionary-Proto-Nuclear Polynesian: the lang_code "poz-pnp-pro"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (Sawaiki · nui), selected by rule
# (README). Stored code poz-pnp-pro.
class WiktionaryPozPnpProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryPozPnpPro
  def kaikki_slug = "wiktionary-poz-pnp-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoNuclearPolynesian.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-Nuclear%20Polynesian/"
  def kaikki_language = "poz-pnp-pro"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "Sawaiki:name" }
    assert_equal "homeland", entry.gloss
    etymons = entry.reflexes.select(&:etymon?)
    assert(etymons.any? { |r| r.lang_code == "poz-pol-pro" && r.relation == "derived" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "nui:adj" }
    descendants = entry.reflexes.reject(&:etymon?)
    assert(descendants.any? { |r| r.lang_code == "haw" && r.word == "nui" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-poz-pnp-pro"]
    assert_equal Nabu::Adapters::WiktionaryPozPnpPro, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-30"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "poz-pnp-pro"
  end

  def test_the_stored_code_reaches_its_reconstructed_stage
    lects = Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects"))
    assert_equal "poz-pnp:pro", lects.resolve("poz-pnp-pro"), "the universal codemap row"
    assert lects.reconstructed?("poz-pnp:pro")
  end
end
