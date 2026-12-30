# frozen_string_literal: true

require "test_helper"

# Wiktionary-Proto-Mordvinic: the lang_code "urj-mdv-pro"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (peŋ · joŋs), selected by rule
# (README). Stored code urj-mdv-pro.
class WiktionaryUrjMdvProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryUrjMdvPro
  def kaikki_slug = "wiktionary-urj-mdv-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoMordvinic.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-Mordvinic/"
  def kaikki_language = "urj-mdv-pro"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "peŋ:noun" }
    assert_equal "tooth", entry.gloss
    etymons = entry.reflexes.select(&:etymon?)
    assert(etymons.any? { |r| r.lang_code == "urj-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "joŋs:noun" }
    descendants = entry.reflexes.reject(&:etymon?)
    assert(descendants.any? { |r| r.lang_code == "myv" && r.word == "ёнкс" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-urj-mdv-pro"]
    assert_equal Nabu::Adapters::WiktionaryUrjMdvPro, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-30"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "urj-mdv-pro"
  end

  def test_the_stored_code_reaches_its_reconstructed_stage
    lects = Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects"))
    assert_equal "urj-mdv:pro", lects.resolve("urj-mdv-pro"), "the universal codemap row"
    assert lects.reconstructed?("urj-mdv:pro")
  end
end
