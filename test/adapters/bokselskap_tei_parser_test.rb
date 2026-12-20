# frozen_string_literal: true

require "test_helper"

# The Bokselskap TEI family, against real files of the publisher's archive
# (restricted: local/fixtures/bokselskap/parser/, trimmed at element
# boundaries — the README there records the recipe). The adapter's own
# test covers the edition-level reading through the fixture archive; this
# file pins the reading-text rules those editions do not reach: the
# expansion branch of a <choice>, struck text, and the section asterisk.
class BokselskapTeiParserTest < Minitest::Test
  P = Nabu::Adapters::BokselskapTeiParser
  DIR = File.join(Nabu::TestSupport.local_fixtures("bokselskap"), "parser")

  def edition(name)
    skip "bokselskap local fixtures absent (never in git)" unless Nabu::TestSupport.local_fixtures?("bokselskap")

    doc = P.load(File.read(File.join(DIR, name)), label: name)
    P::Edition.new.tap { |e| e.read!(doc) }
  end

  def text(edition, start) = edition.passages.find { |p| p[:text].start_with?(start) } || flunk("no #{start}")

  # The ballad edition's diplomatic transcription: <choice> reads its
  # expansion, never the abbreviation dash; struck letters are out.
  def test_a_choice_reads_its_expansion_and_struck_text_is_out
    ballads = edition("NB_Mellomalderballadar_TSB_A_samlet.xml")
    assert_equal "5. Hús å jór dei heve eg mist,", text(ballads, "5. Hús")[:text]
    assert_equal "né datt jomfrúens stóre ór.", text(ballads, "né datt")[:text]
    assert ballads.apparatus?, "the critical apparatus of the ballad edition"
    assert_empty ballads.editorial, "every ballad carries its apparatus"
    assert_equal "verse", text(ballads, "5. Hús")[:annotations]["type"]
  end

  # The asterisk that breaks a chapter into sections is a passage "*" (the
  # page prints it so, and the page route minted it); its page is the
  # running one.
  def test_the_section_asterisk_is_a_passage
    novel = edition("OM_Anker_DetSvakeKjon_tekst.xml")
    stars = novel.passages.select { |p| p[:text] == "*" }
    assert_equal([[2, 12], [2, 15]], stars.map { |p| [p[:division], p[:k]] })
    assert_equal "6", stars.first[:annotations]["page"]
    assert_equal "Anders Krogvigs Minde tilegnet", novel.passages.first[:text], "the dedication, division 1"
    refute novel.apparatus?
  end

  def test_the_header_names_the_source_edition_and_the_dateless_imprint
    skip "bokselskap local fixtures absent (never in git)" unless Nabu::TestSupport.local_fixtures?("bokselskap")

    doc = P.load(File.read(File.join(DIR, "OM_Anker_DetSvakeKjon_tekst.xml")), label: "x")
    header = P.header(doc)
    assert_equal ["Det svake kjøn", "Nini Roll Anker", "Kristiania", "1924"],
                 header.values_at("source_title", "source_author", "source_place", "source_date")
    assert_empty P.dateline_years(doc), "a novel has no dated letters"
  end

  def test_a_malformed_file_is_a_parse_error
    error = assert_raises(Nabu::ParseError) { P.load("<TEI><text>", label: "broken.xml") }
    assert_match(/broken\.xml: malformed XML/, error.message)
  end
end
