# frozen_string_literal: true

require "test_helper"

# Wiktionary-Proto-Khanty: the lang_code "kca-pro"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (jĭŋk · ńāl), selected by rule
# (README). Stored code kca-pro.
class WiktionaryKcaProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryKcaPro
  def kaikki_slug = "wiktionary-kca-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoKhanty.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-Khanty/"
  def kaikki_language = "kca-pro"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "jĭŋk:noun" }
    assert_equal "water", entry.gloss
    etymons = entry.reflexes.select(&:etymon?)
    assert(etymons.any? { |r| r.lang_code == "urj-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "jĭŋk:noun" }
    descendants = entry.reflexes.reject(&:etymon?)
    assert(descendants.any? { |r| r.lang_code == "kca-nor" && r.word == "йиӈк" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-kca-pro"]
    assert_equal Nabu::Adapters::WiktionaryKcaPro, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "kca-pro"
  end

  def test_the_stored_code_reaches_its_reconstructed_stage
    lects = Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects"))
    assert_equal "kca:pro", lects.resolve("kca-pro"), "the universal codemap row"
    assert lects.reconstructed?("kca:pro")
  end
end
