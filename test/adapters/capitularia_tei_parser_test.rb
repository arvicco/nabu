# frozen_string_literal: true

require "test_helper"

module Adapters
  # The capitularia-tei parser family: the reading text of a diplomatic
  # witness block, the edition's capitulary stream, and the datings.
  class CapitulariaTeiParserTest < Minitest::Test
    P = Nabu::Adapters::CapitulariaTeiParser
    FIXTURES = File.join(Nabu::TestSupport.fixtures("capitularia"), "repo")

    def tei(body)
      P.xml(%(<TEI xmlns="http://www.tei-c.org/ns/1.0"><text><body>#{body}</body></text></TEI>), path: "inline")
    end

    def reading(ab_inner)
      doc = tei(%(<ab type="text" xml:id="x-1r-1">#{ab_inner}</ab>))
      P.witness_blocks(doc).first&.text
    end

    def test_expansions_additions_and_run_on_breaks
      assert_equal "uestrae nostro", reading("<choice>\n <abbr>uae</abbr>\n <expan>uestrae</expan>\n</choice> " \
                                             "<choice><abbr>no</abbr><expan>nostro</expan></choice>")
      assert_equal "episcoporum sacramenta", reading("episcop<subst>\n  <del>i</del>\n  <add>orum</add>\n</subst> " \
                                                     "sacra<mod>m</mod>enta")
      assert_equal "habeant . et", reading("habe\n <lb break=\"no\"/>ant . <lb/>et")
    end

    def test_notes_anchors_gaps_and_deletions_are_not_text
      assert_equal "rex faciat", reading("rex <note type=\"editorial\">gek. <mentioned>X</mentioned></note>" \
                                         "<anchor/><gap/><del>non</del> faciat")
      assert_nil reading("<note>only a note</note>"), "a block with no reading text is not a block"
    end

    def test_witness_blocks_take_folio_and_capitulary_from_the_stream
      doc = tei(<<~XML)
        <cb n="3v"/><milestone unit="capitulare" n="BK.77"/>
        <ab type="meta-text" xml:id="x-3v-1">I</ab><ab type="text" xml:id="x-3v-2" corresp="BK.77_1">
        Ut <cb n="4r"/>episcopi</ab><ab type="text" xml:id="x-4r-1">post</ab>
      XML
      blocks = P.witness_blocks(doc)
      assert_equal %w[3v 3v 4r], blocks.map(&:folio)
      assert_equal %w[BK.77 BK.77 BK.77], blocks.map(&:capitulary)
      assert_equal %w[x-3v-1 x-3v-2 x-4r-1], blocks.map(&:id)
    end

    def test_the_edition_stream_skips_commented_capitularies
      path = File.join(FIXTURES, "mss", "bk-textzeuge.xml")
      caps = P.edition(P.xml(File.read(path, encoding: "UTF-8"), path: path))
      assert_equal %w[BK.1 BK.13 BK.68 BK.77 BK.127 BK.156], caps.map(&:bk)
      assert_equal(78, caps.sum { |c| c.blocks.size })
    end

    def test_year_reading
      assert_equal 813, P.year("0813-09")
      assert_equal 779, P.year("0779")
      assert_nil P.year("")
      assert_nil P.year("um 800")
    end
  end
end
