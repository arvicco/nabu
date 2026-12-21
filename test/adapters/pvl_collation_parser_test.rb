# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# PvlCollationParser: the pvl.xml interlinear collation family. The
# fixture is 18 real blocks (README) chosen for the markup the schema
# allows: sup/sub/lb/pb inside words, pageRef, problem, marginalia (text
# and the editions' page,line references), choice/option, note, and the
# textless omitted/end/textEnd/blank/empty witnesses.
class PvlCollationParserTest < Minitest::Test
  FIXTURE = File.join(Nabu::TestSupport.fixtures("pvl-collation"), "pvl.xml")

  def result = @result ||= Nabu::Adapters::PvlCollationParser.new.parse(FIXTURE)

  def reading(siglum, citation) = result.readings.fetch(siglum).find { |row| row.citation == citation }

  def test_every_block_is_read_and_every_siglum_answers
    assert_equal 18, result.blocks
    assert_equal Nabu::Adapters::PvlCollationParser::SIGLA, result.readings.keys
    assert_equal({ "Lav" => 14, "Tro" => 8, "Rad" => 15, "Aka" => 14, "Ipa" => 15, "Xle" => 14, "Kom" => 4,
                   "NAk" => 3, "Tol" => 4, "Bych" => 16, "Shakh" => 15, "Likh" => 16, "Ost" => 15 },
                 result.readings.transform_values(&:size))
  end

  def test_citation_is_column_dot_line_in_file_order_with_upstreams_labels_kept
    assert_equal %w[0.1 0.2 0.3 0.4 1.1 8.22 11.13/14 20.12a 31.22 54.16 56.28 131.11 166.10 281.7 286.7pp],
                 result.readings.fetch("Ipa").map(&:citation)
  end

  def test_superscripts_join_their_word_and_page_refs_leave_the_text
    lav = reading("Lav", "0.1")
    assert_equal "Се повѣсти времѧньных лѣт.", lav.text
    assert_equal ["1v"], lav.annotations["folios"]
  end

  def test_a_line_break_inside_a_word_joins_it
    assert_equal "повесть временных лѣтъ черноризца феѡдосьева", reading("Rad", "0.1").text
  end

  def test_marginal_text_is_the_reading_and_is_recorded
    ipa = reading("Ipa", "0.3")
    assert_equal "рускаꙗ землѧ и хто в неи почалъ пѣрвѣе кнѧжит⁘", ipa.text
    assert_equal ["и хто в неи почалъ пѣрвѣе кнѧжит"], ipa.annotations["marginalia"]
  end

  def test_an_editions_page_line_marginalia_is_a_reference_not_text
    bych = reading("Bych", "241.1")
    refute_includes bych.text, "232,15"
    assert_equal ["232,15"], bych.annotations["folios"]
    refute bych.annotations.key?("marginalia")
  end

  def test_the_first_option_of_a_choice_is_the_text_and_all_options_ride
    ost = reading("Ost", "8.22")
    assert_equal "мытелью, и възьмуть вѣтви", ost.text
    assert_equal [%w[вѣтви вѣникы]], ost.annotations["choices"]
  end

  def test_a_note_leaves_the_text
    shakh = reading("Shakh", "281.7")
    assert_equal ["assigned to 3rd redaction"], shakh.annotations["notes"]
    refute_includes shakh.text, "assigned"
  end

  def test_an_empty_problem_mints_no_empty_annotation
    lav = reading("Lav", "166.10")
    assert lav.text.start_with?(". дотиснувъ сѧ палцемь"), lav.text
    refute lav.annotations.key?("problems")
  end

  def test_textless_witnesses_are_counted_not_minted
    assert_nil reading("Rad", "0.4"), "<omitted/>"
    assert_nil reading("Bych", "20.12a"), "an empty <Bych/>"
    assert_nil reading("Ost", "132.1"), "an empty <Ost/>"
    assert_nil reading("Lav", "241.1"), "a <blank/>"
    assert_nil reading("Lav", "286.7pp"), "Lav is not in the last block at all"
    assert_nil reading("Aka", "286.6"), "<end/>"
    assert_equal 3, result.absent["Lav"], "20.12a and 31.22 omitted, 241.1 blank"
    assert_equal({ "Lav" => 3, "Tro" => 1, "Rad" => 2, "Aka" => 3, "Ipa" => 3, "Xle" => 4, "Bych" => 1,
                   "Shakh" => 1, "Likh" => 1, "Ost" => 1 }, result.absent)
  end

  def test_the_trinity_copy_ends_at_its_text_end
    assert_equal "странѣ нашеи", reading("Tro", "31.22").text
  end

  def test_text_is_nfc_and_whitespace_collapsed
    result.readings.each_value do |rows|
      rows.each do |row|
        assert_equal row.text.unicode_normalize(:nfc), row.text
        refute_match(/\s{2}|\A\s|\s\z/, row.text)
      end
    end
  end

  def test_unknown_markup_and_duplicate_blocks_raise
    Dir.mktmpdir do |dir|
      path = File.join(dir, "pvl.xml")
      File.write(path, %(<pvl><block column="0" line="1"><manuscripts><Lav>а<foo/></Lav></manuscripts>) +
                       %(<paradosis/></block></pvl>))
      assert_raises(Nabu::ParseError) { Nabu::Adapters::PvlCollationParser.new.parse(path) }
      File.write(path, %(<pvl><block column="0" line="1"><paradosis><Ost>а</Ost></paradosis></block>) +
                       %(<block column="0" line="1"><paradosis><Ost>б</Ost></paradosis></block></pvl>))
      error = assert_raises(Nabu::ParseError) { Nabu::Adapters::PvlCollationParser.new.parse(path) }
      assert_match(/0\.1 occurs twice/, error.message)
    end
  end
end
