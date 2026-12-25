# frozen_string_literal: true

require "test_helper"

# The papyri-wl-tei family on single real entry files (the papyri-wl
# fixture tree): the lookup fold of printed forms, and one entry each way.
class PapyriWlTeiParserTest < Minitest::Test
  PARSER = Nabu::Adapters::PapyriWlTeiParser
  ROOT = File.join(Nabu::TestSupport.fixtures("papyri-wl"), "papyri-wl-data", "current")

  def parser(language: "grc", dictionary: "papyri-wl")
    PARSER.new(language: language, dictionary: dictionary,
               dictionaries: { "grc" => "papyri-wl", "la" => "papyri-wl-lat" })
  end

  def test_the_fold_drops_print_signs_and_homograph_numbers
    assert_equal "αβλανα", PARSER.fold("αβλανα[", language: "grc")
    assert_equal "ασζητ", PARSER.fold("]ασζητ", language: "grc")
    assert_equal "σκοπελ", PARSER.fold("σκοπελ( )", language: "grc")
    assert_equal "αν", PARSER.fold("ἄν 2", language: "grc")
    assert_equal "νοισ", PARSER.fold("νοις (?)", language: "grc")
    assert_equal "αδριανη βιβλιοθηκη", PARSER.fold("Ἁδριανὴ βιβλιοθήκη", language: "grc")
    assert_equal "aegyptia dioecesis", PARSER.fold("Aegyptia dioecesis", language: "lat")
  end

  def test_a_greek_entry_file_becomes_one_entry
    e = parser.entry(File.join(ROOT, "grc", "general", "wl-grc-00959.xml"))
    assert_equal %w[wl-grc-00959 ἀννωνάριος αννωναριοσ grc], [e.entry_id, e.headword, e.headword_folded, e.language]
    assert_equal ["P.Erl. Diosp."], e.annotations["volumes"]
    assert_equal([%w[wl-la-00767 papyri-wl-lat]], e.crossrefs.map { |c| [c.target_id, c.to_dictionary] })
  end

  def test_a_latin_entry_file_points_back_into_the_greek_shelf
    e = parser(language: "lat", dictionary: "papyri-wl-lat").entry(File.join(ROOT, "la", "general",
                                                                             "wl-la-01953.xml"))
    assert_equal %w[trulla trulla lat], [e.headword, e.headword_folded, e.language]
    assert_equal([%w[see wl-grc-11842 papyri-wl]], e.crossrefs.map { |c| [c.kind, c.target_id, c.to_dictionary] })
  end
end
