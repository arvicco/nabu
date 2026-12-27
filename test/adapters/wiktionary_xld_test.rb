# frozen_string_literal: true

require "test_helper"

# Wiktionary-Lydian: the lang_code "xld" split of kaikki's wiktextract
# extraction on the shared WiktionaryKaikki base. Trimmed-real fixture: 3
# raw-dump records (𐤠𐤠𐤭𐤠 · 𐤡𐤦𐤭𐤠 · 𐤥𐤠𐤩𐤥𐤤𐤯𐤤𐤮), two selected by rule, 𐤡𐤦𐤭𐤠 for
# its two romanizations (README). Stored code xld.
class WiktionaryXldTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryXld
  def kaikki_slug = "wiktionary-xld"
  def kaikki_filename = "kaikki.org-dictionary-Lydian.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Lydian/"
  def kaikki_language = "xld"
  def kaikki_entry_count = 3

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "𐤠𐤠𐤭𐤠:noun" }
    assert_equal "a yard", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "ine-pro" && r.relation == "derived" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "𐤥𐤠𐤩𐤥𐤤𐤯𐤤𐤮:name" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "grc" && r.word == "Ἀλυάττης" })
  end

  # Wiktionary romanizes 𐤡𐤦𐤭𐤠 pira; the letters' Unicode names spell
  # bira (LYDIAN LETTER B): both conventions are in scholarly use, both
  # ride as lookup keys.
  def test_a_lydian_headword_carries_its_romanization_and_its_letter_names
    entry = kaikki_document.entries.find { |e| e.entry_id == "𐤡𐤦𐤭𐤠:noun" }
    assert_equal "house, home", entry.gloss
    assert_equal({ "romanization" => ["pira"], "letter_names" => ["bira"] }, entry.annotations)
  end

  # Where the letter names spell what Wiktionary gives (aara), no second key.
  def test_letter_names_equal_to_the_romanization_add_nothing
    entry = kaikki_document.entries.find { |e| e.entry_id == "𐤠𐤠𐤭𐤠:noun" }
    assert_equal({ "romanization" => ["aara"] }, entry.annotations)
  end

  def test_the_registry_row_is_wired_on_the_wiktextract_module
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktionary-xld"]
    assert_equal Nabu::Adapters::WiktionaryXld, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
    assert_includes Nabu::Adapters::Wiktextract::FAMILY_CODES, "xld"
  end
end
