# frozen_string_literal: true

require "test_helper"

# Wiktionary-Proto-Eastern Malayo-Polynesian: the lang_code "pqe-pro"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (waiʀ · waiʀ baq), selected by rule
# (README). Stored code pqe-pro.
class WiktionaryPqeProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryPqePro
  def kaikki_slug = "wiktionary-pqe-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoEasternMalayoPolynesian.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-Eastern%20Malayo-Polynesian/"
  def kaikki_language = "pqe-pro"
  def kaikki_entry_count = 2

  # The split carries no typed etymon: the entry reads with its gloss.
  def test_a_known_entry_reads_with_its_gloss
    entry = kaikki_document.entries.find { |e| e.entry_id == "waiʀ baq:noun" }
    assert_equal "floodwater (water of flood)", entry.gloss
    assert_empty entry.reflexes.select(&:etymon?)
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "waiʀ:noun" }
    descendants = entry.reflexes.reject(&:etymon?)
    assert(descendants.any? { |r| r.lang_code == "poz-hce-pro" && r.word == "*waiʀ ~ wayaʀ" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-pqe-pro"]
    assert_equal Nabu::Adapters::WiktionaryPqePro, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-30"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "pqe-pro"
  end

  def test_the_stored_code_reaches_its_reconstructed_stage
    lects = Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects"))
    assert_equal "pqe:pro", lects.resolve("pqe-pro"), "the universal codemap row"
    assert lects.reconstructed?("pqe:pro")
  end
end
