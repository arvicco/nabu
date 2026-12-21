# frozen_string_literal: true

require "test_helper"

# The Digital Mishnah witness-file family: references read off each <ab>'s
# xml:id, the reading text under the house Leiden policy, and the per-unit
# annotations. Fixtures are trimmed real witness files
# (test/fixtures/digital-mishnah/README.md).
class DigitalMishnahTeiParserTest < Minitest::Test
  PARSER = Nabu::Adapters::DigitalMishnahTeiParser
  DIR = File.join(Nabu::TestSupport.fixtures("digital-mishnah"), "mishnah")

  def witness(stem)
    PARSER.new.parse(File.join(DIR, "#{stem}.xml"))
  end

  def unit(stem, order, tractate, citation)
    found = witness(stem).units.find do |candidate|
      [candidate.order, candidate.tractate, candidate.citation] == [order, tractate, citation]
    end
    refute_nil found, "#{stem} has no #{order}.#{tractate} #{citation}"
    found
  end

  # --- references -------------------------------------------------------------

  def test_a_reference_reads_order_tractate_chapter_and_mishnah_off_the_id
    assert_equal [1, 1, 1, 1, ""], PARSER.reference("S07326.1.1.1.1")
    assert_equal [3, 1, 12, 1, ""], PARSER.reference("S07326.3.01.12.01"), "leading zeros read as integers"
    assert_equal [3, 5, 1, 1, "d"], PARSER.reference("S07406.3.5.1.1d"), "the halakhah copy keeps its suffix"
    assert_equal [1, 4, 7, 0, ""], PARSER.reference("S01520.1.4.7.00")
    assert_equal [1, 1, 1, 1, ""], PARSER.reference("P1143297-eSc.1.1.1.1"), "a hyphenated siglum"
    assert_nil PARSER.reference("S07204.1.3.3.")
    assert_nil PARSER.reference("S07326.1.1.H")
    assert_nil PARSER.reference(nil)
  end

  # --- structure ----------------------------------------------------------------

  def test_every_body_ab_becomes_a_unit_and_the_header_is_lifted_whole
    kaufmann = witness("S07326")
    assert_equal([[1, 1, "1.1"], [1, 1, "1.2"], [1, 1, "1.3"], [3, 1, "12.1"], [3, 1, "12.2"], [3, 8, "1.1"]],
                 kaufmann.units.map { |u| [u.order, u.tractate, u.citation] })
    assert_equal "An electronic transcription of Kaufmann MS A50 of the Mishnah",
                 kaufmann.header.at_xpath(".//titleStmt/title").text
    assert_empty kaufmann.unreferenced
  end

  def test_a_file_with_two_text_elements_is_read_whole
    units = witness("S07406").units
    assert_equal([[1, 1, "1.1"], [1, 1, "1.2"], [3, 5, "1.1"], [3, 5, "1.1d"]],
                 units.map { |u| [u.order, u.tractate, u.citation] })
  end

  def test_an_ab_inside_the_header_is_not_text
    units = witness("P1143297-eSc").units
    assert_equal %w[1.1 1.2], units.map(&:citation)
    refute(units.any? { |u| u.text.include?("Copy 3 of the Naples printing") })
  end

  # --- the reading text -------------------------------------------------------------

  def test_scribal_corrections_read_in_leiden_brackets
    first = unit("S07326", 1, 1, "1.1")
    assert_includes first.text, "ואברים ⟦ואכילת פסחים⟧ מצוותן", "a struck-through phrase is kept in ⟦…⟧"
    third = unit("S07326", 1, 1, "1.3")
    assert_includes third.text, "כל אד⟦ן⟧ם קורין", "the erased letter and the overwriting one stay one word"
    assert_includes third.text, "בית שמי {וס} וסיכנתי", "surplus letters read in braces"
  end

  def test_an_inserted_letter_joins_its_word_and_an_inserted_phrase_keeps_its_space
    assert_includes unit("S07326", 1, 1, "1.1").text, "הראשונה דברי אליעזר", "place=implied"
    assert_includes unit("S07326", 1, 1, "1.2").text, "מכן ואילך", "overwritten after an erasure"
    assert_includes unit("S07326", 1, 1, "1.3").text, "בערב כל אדם ייטו", "an add above the line, a phrase"
    assert_includes unit("S07326", 3, 1, "12.2").text, "בסנדל שאינו שלו", "an add above the line inside a word"
  end

  def test_an_unexpanded_abbreviation_keeps_its_mark_and_a_choice_reads_the_expansion
    assert_includes unit("S07326", 1, 1, "1.2").text, "ז׳ מאמתי", "the manuscript's numeral with its mark"
    vatican = unit("S07406", 1, 1, "1.1").text
    assert_includes vatican, "דברי רבי אליעזר וחכמים אומרים"
    assert_includes vatican, "אומרים ⟦נג⟧עד חצות"
    refute_includes vatican, "אליעז׳"
  end

  def test_an_omission_of_the_talmud_is_annotated_never_marked_as_a_lacuna
    vatican = unit("S07406", 1, 1, "1.1")
    assert_equal ["talmud"], vatican.annotations["omitted"]
    refute_includes vatican.text, "[…]"
  end

  def test_a_damaged_passage_carries_the_gap_marker_and_its_annotation
    genizah = witness("S01719").units.find { |u| u.citation == "8.3" }
    assert_includes genizah.text, "[…]"
    assert_equal [{ "extent" => 1, "unit" => "chars" }], genizah.annotations["gaps"]
  end

  def test_empty_stops_and_citation_points_are_word_breaks
    vilna = unit("P179204", 1, 1, "1.3")
    assert_includes vilna.text, "יעמדו שנאמר ובשכבך ובקומך"
    assert_equal ["urn:cts:ancJewLit:hebBible.deuteronomy:6.7"], vilna.annotations["refs"]
    refute_includes unit("P179204", 1, 1, "1.1").text, "להכריזאלו"
  end

  def test_an_orig_reg_pair_keeps_the_pointed_orig_byte_verbatim
    path = File.join(DIR, "S00483.xml")
    pointed = PARSER.new.parse(path).units.find { |u| [u.order, u.tractate, u.citation] == [6, 8, "5.2"] }
    raw = File.read(path, encoding: "UTF-8")[%r{<orig>([^<]+)</orig>\s*<reg>הניתזין</reg>}, 1]
    assert_includes pointed.text, "השט על פני המים #{raw} אינן"
    refute_equal pointed.text.unicode_normalize(:nfc), pointed.text,
                 "Parma's mark order is not NFC-stable and is stored as written (hbo is NFC-exempt)"
    assert_equal ["הניתזין"], pointed.annotations["reg"]
  end

  def test_a_page_without_n_is_labelled_by_its_xml_id
    assert_equal "1vA", unit("S00483", 1, 1, "1.1").annotations["folio"]
    assert_equal "1vA", PARSER.folio(nil, "S00483.1vA")
    assert_equal "22r", PARSER.folio("22r", "S07406.22r")
    assert_nil PARSER.folio(nil, nil)
  end

  # --- annotations ----------------------------------------------------------------

  def test_the_folio_and_the_manuscripts_own_numbering_ride_each_unit
    first = unit("S07326", 1, 1, "1.1")
    assert_equal "1vA", first.annotations["folio"]
    assert_equal %w[2 3 4 5 6], first.annotations["ms_numbering"]
    assert_equal "1vB", unit("S07326", 1, 1, "1.3").annotations["folio"], "a column break inside 1.2 carries on"
  end

  def test_a_note_rides_the_annotations_not_the_text
    genizah = witness("S01719").units.find { |u| u.citation == "8.2" }
    assert_equal ["A slash above the ה in מתה marks the insertion point."], genizah.annotations["notes"]
    refute_includes genizah.text, "slash"
  end

  # The Tosefta witness (restricted: its file states no licence) — word
  # mode and the delSpan deletions.
  def test_word_mode_joins_a_w_across_its_pretty_printed_children
    tosefta = Nabu::TestSupport.local_fixtures("digital-mishnah-tosefta")
    unless Nabu::TestSupport.local_fixtures?("digital-mishnah-tosefta")
      skip "digital-mishnah-tosefta local fixtures absent (never redistributed — bytes live in local/fixtures/)"
    end

    path = File.join(tosefta, "tosefta", "S00040.xml")
    shabbat = ->(parser) { parser.parse(path).units.find { |u| [u.order, u.tractate, u.citation] == [2, 1, "3.9"] } }
    assert_includes shabbat.call(PARSER.new(words: true)).text, "המערה ממיח⟦ל⟧ם למיחם"
    assert_includes shabbat.call(PARSER.new).text, "ממיח⟦ל⟧ ם",
                    "off by default: the Mishnah files' <w> elements hold real spaces"
  end

  def test_malformed_xml_is_a_parse_error
    Dir.mktmpdir do |dir|
      path = File.join(dir, "S0.xml")
      File.write(path, "<TEI><teiHeader></teiHeader><text><body><ab xml:id='S0.1.1.1.1'>x</body></TEI>")
      assert_raises(Nabu::ParseError) { PARSER.new.parse(path) }
    end
  end
end
