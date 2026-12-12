# frozen_string_literal: true

require "test_helper"

module Adapters
  # The generic cdsl-xml parser (CdslDictionaryParser): the pieces no single
  # dictionary fixture pins alone. The per-dictionary behaviour is asserted
  # against real records in the bhsd/pwg/pw/ap90/gra adapter tests.
  class CdslDictionaryParserTest < Minitest::Test
    RV = Nabu::Adapters::MwSigla::WORKS.fetch("RV.")

    def parse(line, **)
      Nabu::Adapters::CdslDictionaryParser.new(language: "san", **).entries([line])
    end

    def test_the_hymn_count_maps_every_boundary
      hymn = Nabu::Adapters::CdslDictionaryParser.method(:grassmann_hymn)
      assert_equal [1, 1], hymn.call(1)
      assert_equal [1, 191], hymn.call(191)
      assert_equal [2, 1], hymn.call(192)
      assert_equal [8, 48], hymn.call(668)
      assert_equal [8, 60], hymn.call(669), "the Vālakhilya hymns are skipped in place"
      assert_equal [8, 103], hymn.call(712)
      assert_equal [9, 1], hymn.call(713)
      assert_equal [10, 191], hymn.call(1017)
      assert_equal [8, 49], hymn.call(1018)
      assert_equal [8, 59], hymn.call(1028)
      assert_nil hymn.call(1029)
    end

    # Verbatim upstream record lines (pw.xml L191 and L337; gra.xml L8727,
    # the second whole-record deletion beside the fixture's L812).
    PW_PRATISAKHYA = "<H1><h><key1>akftasaMhita</key1><key2>akftasaMhita</key2></h><body><s>akftasaMhita</s>  " \
                     "<lex>Adj.</lex> <i>noch nicht in die</i> <is>Saṃhitā</is> <i>umgesetzt</i> " \
                     "<ls>ṚV. PRĀT. 4,7</ls>.</body><tail><L>191</L><pc>1-003-a</pc></tail></H1>"
    PW_HYMN_ONLY = "<H1><h><key1>akzasUkta</key1><key2>akzasUkta</key2></h><body><s>akzasUkta</s>  " \
                   "<lex>n.</lex> <i>das Würfellied,</i> <ab>Bez.</ab> der Hymne <ls>ṚV. 10,34</ls>.</body>" \
                   "<tail><L>337</L><pc>1-004-c</pc></tail></H1>"
    GRA_DELETED = '<H1><h><key1>Sastf</key1><key2>Sa/stf</key2></h><body><chg type="del" n="85" src="gra">' \
                  "<old><b>śástṛ,</b>  <ab>m.</ab>, <i>Zerschneider, Schlächter</i> [<ab>v.</ab> <hom>1.</hom> " \
                  'śas].</old></chg> <div n="TS"><chg type="del" n="85" src="gra"><old>-ā {162,5}.' \
                  "</old></chg></div></body><tail><L>8727</L><pc>1389</pc></tail></H1>"

    # ap90.xml L235: a correction INSIDE an <s>.
    AP90_CHG_IN_S = '<H1><h><key1>aG</key1><key2>aG</key2></h><body><s><chg type="chg" src="cdsl" ' \
                    'date="20170131" href="https://github.com/sanskrit-lexicon/CORRECTIONS/issues/335" ' \
                    'note="missing virama"><old>aGa</old><new>aG</new></chg></s>  = <s>aMG</s> <ab>q. v.</ab> ' \
                    "-(10 <ab>U.</ab>) To wrong, sin.</body><tail><L>235</L><pc>0016-a</pc></tail></H1>"

    def test_a_correction_inside_sanskrit_transcodes_its_new_text
      entry = parse(AP90_CHG_IN_S).first
      assert_equal "agh = aṃgh q. v. -(10 U.) To wrong, sin.", entry.body
    end

    # The siglum must match whole: the Prātiśākhya is not the Saṃhitā.
    def test_a_mapped_siglum_matches_whole
      row = parse(PW_PRATISAKHYA, citation_works: { "ṚV." => RV }).first.citations.first
      assert_equal "ṚV. PRĀT. 4,7", row.label
      assert_nil row.cts_work
    end

    def test_a_hymn_only_tail_stays_at_document_grain
      row = parse(PW_HYMN_ONLY, citation_works: { "ṚV." => RV }).first.citations.first
      assert_equal [RV.urn, nil], [row.cts_work, row.citation]
    end

    def test_a_record_with_no_body_left_after_a_deletion_mints_nothing
      assert_empty parse(GRA_DELETED, rv_links: true)
    end

    def test_frame_lines_mint_nothing
      assert_empty parse(%(<?xml version="1.0" encoding="UTF-8"?>\n))
      assert_empty parse("<gra>\n")
    end
  end
end
