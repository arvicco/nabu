# frozen_string_literal: true

require "test_helper"

# Wiktionary-Proto-Tai: the lang_code "tai-pro"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (ɟaːŋꟲ · C̬.namꟲ), selected by rule
# (README). Stored code tai-pro.
class WiktionaryTaiProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryTaiPro
  def kaikki_slug = "wiktionary-tai-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoTai.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-Tai/"
  def kaikki_language = "tai-pro"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "C̬.namꟲ:noun" }
    assert_equal "water", entry.gloss
    etymons = entry.reflexes.select(&:etymon?)
    assert(etymons.any? { |r| r.lang_code == "qfa-tak-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "ɟaːŋꟲ:noun" }
    descendants = entry.reflexes.reject(&:etymon?)
    assert(descendants.any? { |r| r.lang_code == "skb" && r.word == "ซาง" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-tai-pro"]
    assert_equal Nabu::Adapters::WiktionaryTaiPro, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "tai-pro"
  end

  def test_the_stored_code_reaches_its_reconstructed_stage
    lects = Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects"))
    assert_equal "tai:pro", lects.resolve("tai-pro"), "the universal codemap row"
    assert lects.reconstructed?("tai:pro")
  end
end
