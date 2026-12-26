# frozen_string_literal: true

require "test_helper"

# The ntvmr-tei parser family against the real NTVMR transcript/get answers
# in test/fixtures/ntvmr/transcripts/ (retrieved 2026-11-23, README there):
# 10052 = P52 (pageID=ALL, two folios, part="F"/"I" fragments at the page
# edges, supplied source="na28"), 20189 = 0189 (pageID=ALL, two pages, a
# verse and a word split across the page break, nomina sacra, punctuation),
# 20001 = 01 Sinaiticus cut to Philemon (indexContent=Phlm — OSIS ab n, four
# correcting hands in app/rdg).
class NtvmrTeiParserTest < Minitest::Test
  PARSER = Nabu::Adapters::NtvmrTeiParser
  DIR = File.expand_path("../fixtures/ntvmr/transcripts", __dir__)

  def parse(doc_id) = PARSER.parse(File.read(File.join(DIR, "#{doc_id}.xml")), label: doc_id)

  def verse(doc_id, tail) = parse(doc_id).verses.find { |v| v.urn_tail == tail } || flunk("no #{tail} in #{doc_id}")

  def test_the_header_mines_the_holding_hands_and_the_cc_by_statement
    header = parse("20001").header
    assert_equal "01", header.ga
    assert_equal ["United Kingdom", "London", "British Library", "Add. 43725"],
                 [header.country, header.settlement, header.repository, header.idno]
    assert_equal %w[firsthand corrector2 corrector2a corrector2b], header.hands
    assert_equal "This work is licensed under a Creative Commons Attribution 4.0 Unported License",
                 header.license_statement
    assert_equal "https://creativecommons.org/licenses/by/4.0/", header.license_url
    assert_equal "(C) 2026 Institut für Neutestamentliche Textforschung.", header.copyright
    assert_equal "grc", header.language
  end

  def test_p52_verses_read_restorations_through_and_keep_the_extant_reading
    result = parse("10052")
    assert_equal %w[john.18.31 john.18.32 john.18.33 john.18.37 john.18.38], result.verses.map(&:urn_tail)
    v31 = result.verses.first
    assert_equal "οι ιουδαιοι ημειν ουκ εξεστιν αποκτειναι ουδενα", v31.text
    assert_equal "οι ιουδαι[…]ι ημε[…] ουδενα", v31.annotations["extant"],
                 "every supplied stretch collapses to one […], across word boundaries"
    assert_equal({ "supplied_chars" => 23, "unclear_chars" => 2 }, v31.annotations["leiden"])
    assert_equal ["001r"], v31.annotations["pages"]
    assert_equal "JOHN 18.31", v31.citation
  end

  def test_tokens_carry_the_hub_citation_and_only_non_default_marks
    tokens = verse("10052", "john.18.31").annotations["tokens"]
    assert_equal({ "form" => "οι", "citation_part" => "JOHN 18.31" }, tokens.first)
    assert_equal({ "form" => "ιουδαιοι", "citation_part" => "JOHN 18.31", "supplied" => "partial", "unclear" => 1 },
                 tokens[1])
    assert_equal({ "form" => "ουκ", "citation_part" => "JOHN 18.31", "supplied" => "word" }, tokens[3])
    assert_equal 7, tokens.size
  end

  def test_a_verse_split_by_the_page_break_merges_and_joins_its_split_word
    v12 = verse("20189", "acts.5.12")
    assert_equal 2, v12.annotations["parts"]
    assert_equal %w[15 16], v12.annotations["pages"]
    assert_includes v12.text, "και ησαν ομοθυμαδον παντες",
                    "w part=I (ομοθυμα) + w part=F (δον) across the page are one word"
  end

  def test_nomina_sacra_stay_as_written_and_punctuation_attaches
    v3 = verse("20189", "acts.5.3")
    assert_includes v3.text, "σε το πνα το αγιον· και", "the contracted πνα, the overline dropped; · as written"
    token = v3.annotations["tokens"].find { |t| t["form"] == "πνα" }
    assert_equal "nomen-sacrum", token["abbreviation"]
    assert_equal "partial", token["supplied"], "the α is supplied from NA28 inside the abbreviation"
  end

  def test_osis_keys_read_and_corrections_keep_the_first_hand
    result = parse("20001")
    assert_equal 25, result.verses.size
    assert_equal "phlm.1.1", result.verses.first.urn_tail
    assert_equal "PHILEM 1.1", result.verses.first.citation
    v6 = verse("20001", "phlm.1.6")
    assert_includes v6.text, "οπως η κοινωνια της", "the first hand's κοινωνια stands in the text"
    assert_equal [{ "readings" => [{ "hand" => "firsthand", "type" => "orig", "reading" => "κοινωνια" },
                                   { "hand" => "corrector2", "type" => "corr", "reading" => "διακονια" }] },
                  { "readings" => [{ "hand" => "firsthand", "type" => "orig", "reading" => "" },
                                   { "hand" => "corrector2", "type" => "corr", "reading" => "ιν" }] }],
                 v6.annotations["corrections"]
    assert(v6.annotations["tokens"].find { |t| t["form"] == "κοινωνια" }["corrected"])
  end

  def test_an_ab_without_a_verse_key_falls_back_to_the_page_grain
    xml = File.read(File.join(DIR, "10052.xml")).gsub(/ n="B04K18V3[12]"/, "")
    result = PARSER.parse(xml, label: "keyless")
    assert_equal %w[p001r john.18.33 john.18.37 john.18.38], result.verses.map(&:urn_tail)
    page = result.verses.first
    assert_nil page.key
    assert_equal "001r", page.annotations["page"]
    assert page.text.start_with?("οι ιουδαιοι ημειν"), "both keyless verses of folio 1r join its page passage"
    refute(page.annotations["tokens"].any? { |t| t.key?("citation_part") })
    assert_equal 1, result.page_passages
  end

  def test_an_error_answer_is_not_a_transcription
    error = assert_raises(Nabu::ParseError) { parse("20059") }
    assert_match(/error answer/, error.message)
  end

  def test_a_document_without_a_tei_header_raises_parse_error
    error = assert_raises(Nabu::ParseError) { PARSER.parse("<html><body>Service unavailable</body></html>", label: "x") }
    assert_match(/no teiHeader/, error.message)
  end

  # --- the IGNTP deposit files (test/fixtures/igntp/eph/, README there) ------

  IGNTP = File.expand_path("../fixtures/igntp/eph", __dir__)

  def igntp(number) = PARSER.parse(File.read(File.join(IGNTP, "NT_GRC_#{number}_Eph.xml")), label: number)

  def igntp_verse(file, tail) = igntp(file).verses.find { |v| v.urn_tail == tail } || flunk("no #{tail} in #{file}")

  def test_an_igntp_header_states_cc_by_in_words_and_credits_its_transcribers
    header = igntp("012").header
    assert_equal %w[012 20012], [header.ga, header.key], "title n = the GA number, key = the Liste docID"
    assert_equal "Attribution 4.0 International (CC BY 4.0) Available for re-use under a creative commons " \
                 "license provided attribution is made to the original creators.", header.license_statement
    assert_nil header.license_url, "the deposit headers carry no link"
    refute header.noncommercial
    assert_equal %w[firsthand corrector], header.hands, "the sourceDesc listWit, by xml:id"
    assert_includes header.credits, { "resp" => "Transcribed by", "name" => "Joey McCollum" }
    assert_includes header.credits, { "resp" => "Reconciled by", "name" => "Amy Myshrall" }
    assert_match(/\AVersion 1\.1, created on 17\.09\.2020/, header.edition)
    assert_equal "This work is licensed under a Creative Commons Attribution 4.0 Unported License",
                 igntp("P92").header.license_statement, "the INTF-made files: the Unported statement, no link"
  end

  def test_a_noncommercial_header_is_flagged_and_its_statement_kept_never_read_as_cc_by
    header = igntp("1837").header
    assert header.noncommercial
    assert_match(/\(Creative Commons by-nc-sa\)\z/, header.license_statement)
    assert_nil header.license_url
  end

  def test_the_title_and_colophon_are_passages_citing_no_hub_verse
    result = igntp("012")
    assert_equal %w[eph.inscriptio eph.1.1 eph.1.2 eph.1.3 eph.4.26 eph.subscriptio], result.verses.map(&:urn_tail)
    title = result.verses.first
    assert_equal "αρχεται προς εφεσιους·", title.text
    assert_nil title.citation
    refute(title.annotations["tokens"].any? { |t| t.key?("citation_part") })
    assert_equal "ετελεσθη επιστολη προς εφεσιους", result.verses.last.text
    assert_equal ["68v"], result.verses.last.annotations["pages"]
  end

  def test_a_margin_seg_rides_margins_and_its_chapter_numbers_and_furniture_read_as_nothing
    v1 = igntp_verse("012", "eph.1.1")
    refute_includes v1.text, "ουσια", "a marginal gloss is not the first hand's text"
    assert_includes v1.text, "τοις αγιοις τοις ουσιν εν· εφεσω"
    assert_equal [{ "place" => "margin/lineleft", "reading" => "ουσια" }], v1.annotations["margins"]
    title = igntp_verse("012", "eph.inscriptio")
    assert_nil title.annotations["margins"], "the page-top chapter number (num) and running title (fw) read nothing"
    refute_match(/EPH|61/, title.text)
  end

  def test_a_seg_inside_a_correction_is_that_hands_reading
    v11 = igntp_verse("P92", "eph.1.11")
    assert_equal [{ "readings" => [{ "hand" => "firsthand", "type" => "orig", "reading" => "" },
                                   { "hand" => "corrector", "type" => "corr", "reading" => "και" }] }],
                 v11.annotations["corrections"]
    assert_nil v11.annotations["margins"]
    assert v11.text.start_with?("[…] εν ω εκληρωθημεν"), "the corrector's above-line και is not the text"
  end

  def test_a_verse_written_twice_is_a_second_occurrence_never_doubled
    result = igntp("2008")
    assert_equal %w[eph.4.15 eph.4.16 eph.4.16.b eph.4.17], result.verses.map(&:urn_tail)
    first, again = result.verses[1, 2]
    assert first.text.end_with?("την αυξησιν του σωματος ποιειται")
    assert_nil first.annotations["occurrence"]
    assert again.text.end_with?("ποιειται εις οικοδομην εαυτου εν αγαπη")
    assert_equal 2, again.annotations["occurrence"]
    assert_equal "EPH 4.16.B", again.citation
    assert_equal ["EPH 4.16.B"], again.annotations["tokens"].map { |t| t["citation_part"] }.uniq
  end

  def test_a_lectionary_reading_a_verse_in_three_lections_keeps_each_occurrence
    tails = igntp("L156").verses.map(&:urn_tail)
    assert_equal %w[eph.1.15 eph.1.16 eph.1.17 eph.1.16.b eph.1.17.b eph.1.18 eph.1.16.c eph.1.17.c eph.1.18.b],
                 tails
    second = igntp_verse("L156", "eph.1.16.b")
    assert second.text.start_with?("αδελφοι ου παυομαι"), "the lection's incipit as written"
    assert_equal %w[135v 136r], second.annotations["pages"]
  end

  def test_interleaved_page_split_parts_merge_per_verse
    result = igntp("1838")
    assert_equal %w[eph.inscriptio eph.1.1 eph.3.11 eph.3.12], result.verses.map(&:urn_tail)
    v11, v12 = result.verses.last(2)
    assert_equal [2, 2], [v11.annotations["parts"], v12.annotations["parts"]]
    assert_equal "κατα προθεσιν των αιωνων ην εποιησεν εν χω ιυ τω κω ημων", v11.text
    assert_equal "εν ω εχωμεν την παρρησιαν και την προσαγωγην εν πεποιθησει δια της πιστεως αυτου", v12.text
  end

  # GA 655 (eData 1367): the title names "GA655" with no key; the Liste
  # number stands in an altIdentifier.
  def test_a_liste_alt_identifier_stands_in_for_a_missing_title_key
    path = File.expand_path("../fixtures/igntp/mark/NT_GRC_655_Mark.xml", __dir__)
    header = PARSER.parse(File.read(path), label: "655").header
    assert_equal %w[GA655 30655], [header.ga, header.key]
  end

  # COMPAUL's Ambrosiaster (eData 212): the incipit stands in div
  # type="incipit" n="B09incipit" around an ab with no n — keyed by the div,
  # not the page; the title and the VL/GA altIdentifiers ride the header.
  def test_an_n_less_ab_in_an_incipit_div_takes_the_divs_key
    path = File.expand_path("../fixtures/compaul/gal/09_AMst.xml", __dir__)
    result = PARSER.parse(File.read(path), label: "AMst")
    assert_equal %w[gal.incipit gal.1.1 gal.1.2], result.verses.map(&:urn_tail)
    assert_equal [0, nil], [result.page_passages, result.verses.first.citation]
    assert_equal "A Transcription of Galatians in the commentary of 'Ambrosiaster'", result.header.title
    claromontanus = File.expand_path("../fixtures/compaul/gal/09_VL75.xml", __dir__)
    assert_equal({ "VL" => "75", "Gregory-Aland" => "06" },
                 PARSER.parse(File.read(claromontanus), label: "VL75").header.alt_identifiers)
  end

  # The Coptic Pauline files (eData 1271): the statement links the by-sa
  # deed inside a CDATA snippet; the copyright snippet breaks its line.
  def test_a_cc_by_sa_deed_link_is_the_statement
    path = File.expand_path("../fixtures/igntp-coptic/gal/NT_COP_ly3_Gal.xml", __dir__)
    header = PARSER.parse(File.read(path), label: "ly3").header
    assert_equal "This work is licensed under a Creative Commons Attribution-ShareAlike 4.0 International License",
                 header.license_statement
    assert_equal "https://creativecommons.org/licenses/by-sa/4.0/", header.license_url
    refute header.noncommercial
    assert header.copyright.start_with?("(C) 2025 Akademie der Wissenschaften zu Göttingen Digitale")
  end

  def test_the_book_table_is_the_na_order_with_the_hub_tokens
    assert_equal 27, PARSER::BOOKS.size
    assert_equal %w[Phlm phlm PHILEM], PARSER::BOOKS.fetch(18)
    assert_equal %w[Acts acts ACTS], PARSER::BOOKS.fetch(5)
    assert_equal %w[Rev rev REV], PARSER::BOOKS.fetch(27)
  end
end
