# frozen_string_literal: true

require "test_helper"

# Wiktionary-Luwian: the lang_code "xlu"
# split of kaikki's wiktextract extraction on the shared WiktionaryKaikki base.
# Trimmed-real fixture: 2 raw-dump records (ad- · 𔗬𔖱𔕸𔓊𔗬𔗔), selected by rule
# (README). Stored code xlu.
class WiktionaryXluTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryXlu
  def kaikki_slug = "wiktionary-xlu"
  def kaikki_filename = "kaikki.org-dictionary-Luwian.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Luwian/"
  def kaikki_language = "xlu"
  def kaikki_entry_count = 2

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "ad-:root" }
    assert_equal "to eat", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "ine-ana-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "𔗬𔖱𔕸𔓊𔗬𔗔:name" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "akk-nas" && r.word == "𒁹𒌨𒁄𒀀" })
  end

  def test_the_registry_row_waits_unwired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-xlu"]
    assert_equal Nabu::Adapters::WiktionaryXlu, entry.adapter_class
    refute entry.wired, "wired flips after the verified first sync"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "xlu"
  end
end
