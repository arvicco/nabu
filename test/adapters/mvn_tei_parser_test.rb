# frozen_string_literal: true

require "test_helper"

module Adapters
  # The mvn-tei parser family over real MVN witness files, read straight
  # from the middle-dutch-witnesses fixture zip (a verbatim-member trim of
  # the controlcorpus deposit).
  class MvnTeiParserTest < Minitest::Test
    ZIP = File.join(Nabu::TestSupport.fixtures("middle-dutch-witnesses"), "controlcorpus-v1.zip")
    PREFIX = "SofieMoors-controlcorpus-19898df/"

    def witness(path)
      @witnesses ||= {}
      @witnesses[path] ||= begin
        zip = Nabu::Adapters::SourceRead.zip_file(ZIP)
        entry = zip.entries.find { |e| e.name == "#{PREFIX}#{path}".b } || flunk("#{path} not in the fixture")
        Nabu::Adapters::MvnTeiParser.new.parse_xml(
          Nabu::Adapters::SourceRead.utf8_member(zip, entry, label: path), label: path
        )
      end
    end

    def verse(path, number) = witness(path).verses.find { |v| v.n == number } || flunk("#{number} missing")

    def test_reads_the_header_msdesc
      w = witness("karelendeelegast/data/xml/xml_A.xml")
      assert_equal "Karel ende Elegast", w.title
      assert_equal "A", w.ms_name
      assert_equal [Nabu::Adapters::MvnTeiParser::Holding.new(settlement: "The Hague",
                                                              institution: "National Library of the Netherlands",
                                                              idno: "169 G 63")], w.holdings
      assert_equal "incunable", w.form
      assert_equal "Delft", w.orig_place
      assert_equal "29/11/1486 - 26/06/1488", w.orig_date
      assert_equal %w[1486 1488], [w.not_before, w.not_after]
    end

    def test_a_print_names_every_holding_copy
      holdings = witness("dietschecatoen/data/xml/xml_d1.xml").holdings
      assert_equal 4, holdings.size
      assert_equal "DC(L)M, W 148", holdings.first.idno
      assert_equal "Erfgoedbibliotheek Hendrik Conscience", holdings.last.institution
    end

    def test_reading_and_diplomatic_forms_of_one_verse
      v = verse("karelendeelegast/data/xml/xml_A.xml", "A_KE_0003")
      assert_equal "Het was op enen auontstont", v.reading
      assert_equal "Het was op ene̅ auontsto̅t", v.diplomatic
      assert_equal "2r", v.folio
      assert_equal "3", v.line
    end

    def test_gap_del_and_unclear
      assert_equal "[...]", verse("karelendeelegast/data/xml/xml_A.xml", "A_KE_1447").reading
      deleted = verse("scolastica/data/xml/xml_O.xml", "O_sample3_17635")
      assert_equal "gafmen Judit als ic las", deleted.reading
      assert_equal ["w"], deleted.deleted
      assert_equal "Die ghene die in haren sinne",
                   verse("dietschecatoen/data/xml/xml_Br.xml", "Br_prologue_0001").reading
    end

    def test_missing_verse_notes_are_counted_not_read
      w = witness("karelendeelegast/data/xml/xml_F.xml")
      assert_equal 2, w.missing
      assert_equal 36, w.verses.size
    end

    def test_strophe_and_part
      v = verse("dietschecatoen/data/xml/xml_M.xml", "M_I,11_0001")
      assert_equal "I,11", v.strophe
      assert_equal "disticha", v.part
    end

    # Rijmbijbel E (not in the trim) closes its <history> inside a stray
    # <p>; the same shape cut from the real O header must still date it.
    def test_the_origin_is_found_below_a_stray_paragraph
      zip = Nabu::Adapters::SourceRead.zip_file(ZIP)
      path = "#{PREFIX}scolastica/data/xml/xml_O.xml"
      real = Nabu::Adapters::SourceRead.utf8_member(zip, zip.entries.find { |e| e.name == path.b }, label: path)
      assert_includes real, "</origin></history></msDesc>"
      altered = real.sub("<history>", "<p><history>")
                    .sub("</origin></history></msDesc>", "</origin></history></p></msDesc>")
      assert_equal "1450-1475", Nabu::Adapters::MvnTeiParser.new.parse_xml(altered, label: "O").orig_date
    end

    def test_an_unknown_glyph_fails_loudly
      zip = Nabu::Adapters::SourceRead.zip_file(ZIP)
      path = "#{PREFIX}karelendeelegast/data/xml/xml_V.xml"
      entry = zip.entries.find { |e| e.name == path.b }
      real = Nabu::Adapters::SourceRead.utf8_member(zip, entry, label: path)
      assert_includes real, 'ref="#bar"'
      altered = real.sub('ref="#bar"', 'ref="#nosuch"')
      error = assert_raises(Nabu::ParseError) { Nabu::Adapters::MvnTeiParser.new.parse_xml(altered, label: "V") }
      assert_match(/nosuch/, error.message)
    end
  end
end
