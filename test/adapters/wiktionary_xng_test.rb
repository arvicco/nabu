# frozen_string_literal: true

require "test_helper"

# Wiktionary-Middle Mongol: the lang_code "xng"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (ᠬᠠᠭᠠᠨ · ᠠᠯᠲᠠᠨ), selected by rule
# (README). Stored code xng.
class WiktionaryXngTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryXng
  def kaikki_slug = "wiktionary-xng"
  def kaikki_filename = "kaikki.org-dictionary-MiddleMongol.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Middle%20Mongol/"
  def kaikki_language = "xng"
  def kaikki_entry_count = 2

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "ᠬᠠᠭᠠᠨ:adj" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "mn" && r.word == "ᠬᠠᠭᠠᠨ" })
  end

  def test_the_second_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "ᠠᠯᠲᠠᠨ:adj" }
    assert_equal "golden", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "xgn-pro" && r.relation == "inherited" })
  end

  def test_the_registry_row_waits_unwired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-xng"]
    assert_equal Nabu::Adapters::WiktionaryXng, entry.adapter_class
    refute entry.wired, "wired flips after the verified first sync"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "xng"
  end
end
