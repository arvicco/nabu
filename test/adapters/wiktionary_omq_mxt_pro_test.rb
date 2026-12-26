# frozen_string_literal: true

require "test_helper"

# Wiktionary-Proto-Mixtec: the lang_code "omq-mxt-pro"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (íkú · tútù), selected by rule
# (README). Stored code omq-mxt-pro.
class WiktionaryOmqMxtProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryOmqMxtPro
  def kaikki_slug = "wiktionary-omq-mxt-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoMixtec.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-Mixtec/"
  def kaikki_language = "omq-mxt-pro"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "tútù:noun" }
    assert_equal "amate paper", entry.gloss
    etymons = entry.reflexes.select(&:etymon?)
    assert(etymons.any? { |r| r.lang_code == "nai-miz-pro" && r.relation == "derived" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "íkú:adv" }
    descendants = entry.reflexes.reject(&:etymon?)
    assert(descendants.any? { |r| r.lang_code == "mih" && r.word == "icu" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-omq-mxt-pro"]
    assert_equal Nabu::Adapters::WiktionaryOmqMxtPro, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "omq-mxt-pro"
  end

  def test_the_stored_code_reaches_its_reconstructed_stage
    lects = Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects"))
    assert_equal "omq-mxt:pro", lects.resolve("omq-mxt-pro"), "the universal codemap row"
    assert lects.reconstructed?("omq-mxt:pro")
  end
end
