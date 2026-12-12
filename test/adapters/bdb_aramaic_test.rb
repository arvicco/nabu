# frozen_string_literal: true

require "test_helper"

# The Biblical Aramaic part of Brown–Driver–Briggs on the SefariaLexicon
# base. Trimmed-real fixture: 3 entry documents of the dump's
# lexicon_entry collection (אֶ֫בֶן, אֱדַ֫יִן, אוה — accented headwords, Daniel
# and Ezra references, links into the Hebrew BDB) + a "BDB Dictionary"
# specimen (the Hebrew part is its own shelf), verbatim bytes.
class BdbAramaicTest < Minitest::Test
  include StoreTestDB
  include SefariaLexiconChecks

  def lexicon_adapter_class = Nabu::Adapters::BdbAramaic
  def lexicon_source = "bdb-aramaic"
  def lexicon_shelf = "bdb-aramaic"
  def lexicon_entry_ids = %w[BDBA0006 BDBA0008 BDBA0014]
  def lexicon_language = "arc"
  def lexicon_license_class = "open"
  def lexicon_foreign = "BDB Dictionary"

  # The accented headword displays verbatim (arc is NFC-exempt); the fold
  # drops the points and the accent.
  def test_an_accented_headword_folds_to_its_consonants
    stone = lexicon_entry("BDBA0006")
    assert_equal "אֶ֫בֶן", stone.headword
    assert_equal "אבן", stone.headword_folded
    assert_equal "arc", stone.language
    assert_empty stone.annotations, "every entry is the shelf language"
  end

  def test_daniel_refs_land_on_the_held_oshb_daniel
    rows = lexicon_entry("BDBA0006").citations
    refute_empty rows
    daniel = rows.select { |row| row.urn_raw.start_with?("Daniel ") }
    refute_empty daniel
    assert(daniel.all? { |row| row.cts_work == "urn:nabu:oshb:dan" && row.citation.match?(/\A\d+\.\d+\z/) })
  end

  # A link into the Hebrew BDB is a cross-dictionary crossref onto bdb-full.
  def test_a_link_into_the_hebrew_bdb_points_at_the_bdb_full_shelf
    rows = lexicon_document.flat_map(&:crossrefs)
    hebrew = rows.select { |row| row.to_dictionary == "bdb-full" }
    refute_empty hebrew
    assert(hebrew.all? { |row| row.kind == "see" && row.target_folded })
    assert(rows.none? { |row| row.to_dictionary == "bdb-aramaic" }, "own-shelf refs carry no to_dictionary")
  end
end
