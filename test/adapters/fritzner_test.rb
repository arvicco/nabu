# frozen_string_literal: true

require "test_helper"

# Fritzner, Ordbog over det gamle norske Sprog, on the DefinitionsJsonShelf
# base with the Fritzner pipe-text parser. Trimmed-real fixture: 7 lines
# of reader/resources/dictionary.txt (-æri · the æ homograph pair · heimr
# · hetta, whose definition carries a literal "|" · kafl? · the stray
# "Side" page-header line).
class FritznerTest < Minitest::Test
  include StoreTestDB
  include DefinitionsShelfChecks

  def shelf_adapter_class = Nabu::Adapters::Fritzner
  def shelf_slug = "fritzner"
  def shelf_url = "https://github.com/stscoundrel/old-norwegian-dictionary-builder"
  def shelf_language = "non"
  def shelf_entry_count = 6
  def shelf_license_pattern = %r{MIT License / Copyright \(c\) 2022 Sampo Silvennoinen}
  def shelf_skip_patterns = []

  def test_the_probe_word_reads_with_its_word_class
    heimr = shelf_entry("heimr")
    assert_equal "heimr", heimr.headword_folded
    assert heimr.body.start_with?("heimr, m. (G. -s, N. Pl. -ar) 1) Sted hvor nogen har sit Hjem")
    assert_equal({ "pos" => "m" }, heimr.annotations)
    assert_nil heimr.gloss
  end

  def test_the_homograph_pair_is_numbered_in_file_order
    assert_equal "adv", shelf_entry("æ:1").annotations["pos"]
    assert_equal "Interjection", shelf_entry("æ:2").annotations["pos"]
  end

  # The builder writes "uten ordklasse" ("without word class") where the
  # book prints none — its placeholder, not a word class: no annotation.
  def test_the_builder_placeholder_is_not_a_word_class
    assert_empty shelf_entry("-æri").annotations
  end

  # A literal "|" inside a definition stays in the body (the builder's own
  # reader keeps only the third field and drops the rest).
  def test_a_pipe_inside_the_definition_is_kept
    hetta = shelf_entry("hetta")
    assert_match(/paw-ren, \| drugen erstlich/, hetta.body)
  end

  def test_an_uncertain_headword_keeps_its_question_mark
    assert_equal "m", shelf_entry("kafl?").annotations["pos"]
  end

  # The one line without the three fields (a stray page header) is
  # skipped by rule inside the parse, never an entry.
  def test_the_page_header_line_is_skipped
    assert_nil shelf_entry("Side")
    parser = Nabu::Adapters::FritznerTxtParser.new(language: "non")
    parser.entries(File.join(shelf_fixtures, "reader/resources/dictionary.txt"))
    assert_equal 1, parser.skipped
  end
end
