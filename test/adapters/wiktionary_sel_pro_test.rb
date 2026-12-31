# frozen_string_literal: true

require "test_helper"

# Wiktionary-Proto-Selkup: the lang_code "sel-pro"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (küšə · timə), selected by rule
# (README). Stored code sel-pro.
class WiktionarySelProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionarySelPro
  def kaikki_slug = "wiktionary-sel-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoSelkup.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-Selkup/"
  def kaikki_language = "sel-pro"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "küšə:noun" }
    assert_equal "urine", entry.gloss
    etymons = entry.reflexes.select(&:etymon?)
    assert(etymons.any? { |r| r.lang_code == "syd-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "timə:noun" }
    descendants = entry.reflexes.reject(&:etymon?)
    assert(descendants.any? { |r| r.lang_code == "sel-nor" && r.word == "ті̄мы" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-sel-pro"]
    assert_equal Nabu::Adapters::WiktionarySelPro, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-30"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "sel-pro"
  end

  def test_the_stored_code_reaches_its_reconstructed_stage
    lects = Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects"))
    assert_equal "sel:pro", lects.resolve("sel-pro"), "the universal codemap row"
    assert lects.reconstructed?("sel:pro")
  end
end
