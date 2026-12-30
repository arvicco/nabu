# frozen_string_literal: true

require "test_helper"

# Wiktionary-Proto-Kuki-Chin: the lang_code "tbq-kuk-pro"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (tsiŋ-hŋia · khlaa), selected by rule
# (README). Stored code tbq-kuk-pro.
class WiktionaryTbqKukProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryTbqKukPro
  def kaikki_slug = "wiktionary-tbq-kuk-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoKukiChin.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-Kuki-Chin/"
  def kaikki_language = "tbq-kuk-pro"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "khlaa:noun" }
    assert_equal "month", entry.gloss
    etymons = entry.reflexes.select(&:etymon?)
    assert(etymons.any? { |r| r.lang_code == "sit-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "tsiŋ-hŋia:noun" }
    descendants = entry.reflexes.reject(&:etymon?)
    assert(descendants.any? { |r| r.lang_code == "cnh" && r.word == "cenghngia" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-tbq-kuk-pro"]
    assert_equal Nabu::Adapters::WiktionaryTbqKukPro, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-30"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "tbq-kuk-pro"
  end

  def test_the_stored_code_reaches_its_reconstructed_stage
    lects = Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects"))
    assert_equal "tbq-kuk:pro", lects.resolve("tbq-kuk-pro"), "the universal codemap row"
    assert lects.reconstructed?("tbq-kuk:pro")
  end
end
