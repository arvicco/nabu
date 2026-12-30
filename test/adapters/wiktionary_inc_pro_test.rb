# frozen_string_literal: true

require "test_helper"

# Wiktionary-Proto-Indo-Aryan: the lang_code "inc-pro"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (Hagníṣ · Háykas), selected by rule
# (README). Stored code inc-pro.
class WiktionaryIncProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryIncPro
  def kaikki_slug = "wiktionary-inc-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoIndoAryan.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-Indo-Aryan/"
  def kaikki_language = "inc-pro"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "Hagníṣ:noun" }
    assert_equal "fire", entry.gloss
    etymons = entry.reflexes.select(&:etymon?)
    assert(etymons.any? { |r| r.lang_code == "iir-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "Háykas:num" }
    descendants = entry.reflexes.reject(&:etymon?)
    assert(descendants.any? { |r| r.lang_code == "hit" && r.word == "𒀀𒄿𒅗𒉿𒅈𒋫𒀭𒈾" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-inc-pro"]
    assert_equal Nabu::Adapters::WiktionaryIncPro, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-30"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "inc-pro"
  end

  def test_the_stored_code_reaches_its_reconstructed_stage
    lects = Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects"))
    assert_equal "inc:pro", lects.resolve("inc-pro"), "the universal codemap row"
    assert lects.reconstructed?("inc:pro")
  end
end
