# frozen_string_literal: true

require "test_helper"

# Wiktionary-Proto-Hmong-Mien: the lang_code "hmx-pro"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (m-nɔk · mblet), selected by rule
# (README). Stored code hmx-pro.
class WiktionaryHmxProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryHmxPro
  def kaikki_slug = "wiktionary-hmx-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoHmongMien.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-Hmong-Mien/"
  def kaikki_language = "hmx-pro"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "mblet:noun" }
    assert_equal "tongue", entry.gloss
    etymons = entry.reflexes.select(&:etymon?)
    assert(etymons.any? { |r| r.lang_code == "och" && r.relation == "borrowed" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "m-nɔk:noun" }
    descendants = entry.reflexes.reject(&:etymon?)
    assert(descendants.any? { |r| r.lang_code == "hmn-pro" && r.word == "*m-nɔŋᶜ" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-hmx-pro"]
    assert_equal Nabu::Adapters::WiktionaryHmxPro, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-30"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "hmx-pro"
  end

  def test_the_stored_code_reaches_its_reconstructed_stage
    lects = Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects"))
    assert_equal "hmx:pro", lects.resolve("hmx-pro"), "the universal codemap row"
    assert lects.reconstructed?("hmx:pro")
  end
end
