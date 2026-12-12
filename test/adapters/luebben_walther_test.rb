# frozen_string_literal: true

require "test_helper"

# Lübben & Walther's Mittelniederdeutsches Handwörterbuch (1888) on the
# GutenbergDictionary base. Trimmed-real fixture: byte-verbatim line ranges
# of the Gutenberg HTML edition (ebook 61948) — the head, the A heading and
# its first 26 articles (the acht homographs, the bracketed acht(-, ach-,
# ac)bar), the compound with a bracketed first element ((ambachts)-,
# amptsbêr), (bak-), backisern, the two transcription glitches
# (b<b>alch-penninge</b>, an unbolded grôtmodigen), hense … henser, the V
# heading with the authors' letter note, the last articles of W, the Z
# heading and the transcribers' notes that close the region — plus the
# plain-text twin's first lines.
class LuebbenWaltherTest < Minitest::Test
  include StoreTestDB
  include GutenbergDictionaryChecks

  def gutenberg_adapter_class = Nabu::Adapters::LuebbenWalther
  def gutenberg_slug = "luebben-walther"
  def gutenberg_ebook = 61_948
  def gutenberg_mirror_url = "https://gutenberg.pglaf.org/6/1/9/4/61948/61948-h/61948-h.htm"
  def gutenberg_language = "gml"
  def gutenberg_entry_count = 42

  def test_the_census_accounts_for_every_block
    parser = Nabu::Adapters::LuebbenWaltherParser.new
    parser.entries(File.join(gutenberg_fixtures, gutenberg_html))
    assert_equal({ letter_heading: 3, entries: 42, letter_note: 1 }, parser.census)
  end

  def test_hense_reads_with_its_variant_grammar_and_gloss
    hense = gutenberg_entry("hense")
    assert_equal "hense, hanse", hense.key_raw
    assert_equal "hense", hense.headword_folded
    assert_equal "Gesellschaft", hense.gloss
    assert_equal({ "grammar" => "f.", "variants" => ["hanse"] }, hense.annotations)
    assert_match(/Bund der niederd\. Städte/, hense.body)
  end

  # The book prints the same head three times: numbered in file order.
  def test_homographs_are_numbered_and_the_sense_numbers_stay_out_of_the_gloss
    assert_equal %w[acht:1 acht:2 acht:3],
                 gutenberg_document.entries.select { |entry| entry.headword == "acht" }.map(&:entry_id)
    assert_equal "Acht, Aufmerksamkeit, Sorgfalt", gutenberg_entry("acht:3").gloss
    assert_equal "Acht, Verfestung des Königs", gutenberg_entry("acht:2").gloss
  end

  def test_bracketed_alternatives_fold_away
    bar = gutenberg_entry("acht(-, ach-, ac)bar")
    assert_equal "achtbar", bar.headword_folded
    assert_equal "ansehnlich, herrlich, bes. als Titelbezeichnung grosser Herren", bar.gloss
  end

  def test_a_bound_first_element_is_a_variant_not_the_headword
    assert_equal ["(ambachts)-"], gutenberg_entry("amptsbêr").annotations["variants"]
    assert_equal ["(bak-)"], gutenberg_entry("backisern").annotations["variants"]
    assert_equal "Backeisen, d. h. Eisen (eisernes Gerät) zum Backen von Kuchen", gutenberg_entry("backisern").gloss
  end

  def test_the_transcription_glitches_still_open_entries
    assert_equal "balchpenninge", gutenberg_entry("balch-penninge").headword_folded
    unbolded = gutenberg_entry("grôtmodigen")
    assert_equal "sw. v.", unbolded.annotations["grammar"]
    assert_equal "grossen Mut machen, anfeuern", unbolded.gloss
  end

  def test_a_pointer_article_mints_an_equals_crossref
    link = sole(gutenberg_entry("wûste").crossrefs)
    assert_equal ["equals", "= wôste", "wôste", "woste"], [link.kind, link.label, link.target, link.target_folded]
    assert_nil link.target_id
  end

  def test_the_authors_letter_note_is_not_an_entry
    gutenberg_document.entries.each { |entry| refute_match(/steht gegen Ausgang des Mittelalters/, entry.body) }
  end
end
