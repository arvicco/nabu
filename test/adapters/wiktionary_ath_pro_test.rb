# frozen_string_literal: true

require "test_helper"

# Wiktionary-Proto-Athabaskan: the lang_code "ath-pro"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (-weˑdžʷ · wa̓l), selected by rule
# (README). Stored code ath-pro.
class WiktionaryAthProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryAthPro
  def kaikki_slug = "wiktionary-ath-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoAthabaskan.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-Athabaskan/"
  def kaikki_language = "ath-pro"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "-weˑdžʷ:root" }
    assert_equal "to become cooked by boiling", entry.gloss
    etymons = entry.reflexes.select(&:etymon?)
    assert(etymons.any? { |r| r.lang_code == "xnd-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "-weˑdžʷ:root" }
    descendants = entry.reflexes.reject(&:etymon?)
    assert(descendants.any? { |r| r.lang_code == "aht" && r.word == "laets" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-ath-pro"]
    assert_equal Nabu::Adapters::WiktionaryAthPro, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "ath-pro"
  end

  def test_the_stored_code_reaches_its_reconstructed_stage
    lects = Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects"))
    assert_equal "ath:pro", lects.resolve("ath-pro"), "the universal codemap row"
    assert lects.reconstructed?("ath:pro")
  end
end
