# frozen_string_literal: true

require "test_helper"

# Wiktionary-test_a_descendant_tree_mints_its_reflex: the lang_code
# "qfa-yen-pro" split of kaikki's wiktextract extraction on the shared
# WiktionaryKaikki base. Trimmed-real fixture: 2 raw-dump records (aw · aw),
# selected by rule (README). Stored code qfa-yen-pro.
class WiktionaryQfaYenProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryQfaYenPro
  def kaikki_slug = "wiktionary-qfa-yen-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoYeniseian.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-Yeniseian/"
  def kaikki_language = "qfa-yen-pro"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "aw:pron" }
    assert_equal "thou (second person singular personal pronoun (2SGpp))", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "qfa-yen-pro" && r.relation == "derived" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "aw:pron:2" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "xrn" && r.word == "au" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-qfa-yen-pro"]
    assert_equal Nabu::Adapters::WiktionaryQfaYenPro, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-23"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "qfa-yen-pro"
  end
end
