# frozen_string_literal: true

require "test_helper"

# Wiktionary-test_a_descendant_tree_mints_its_reflex: the lang_code "euq-pro"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (-ossu · (h)erauts), selected by rule
# (README). Stored code euq-pro.
class WiktionaryEuqProTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryEuqPro
  def kaikki_slug = "wiktionary-euq-pro"
  def kaikki_filename = "kaikki.org-dictionary-ProtoBasque.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Proto-Basque/"
  def kaikki_language = "euq-pro"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "-ossu:suffix" }
    assert_equal "toponymic and personal name suffix.", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "cel-gau" && r.relation == "borrowed" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "(h)erauts:noun" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "la" && r.word == "Herauscorritse" })
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-euq-pro"]
    assert_equal Nabu::Adapters::WiktionaryEuqPro, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-23"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "euq-pro"
  end
end
