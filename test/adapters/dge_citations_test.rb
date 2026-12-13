# frozen_string_literal: true

require "test_helper"

# The DGE abbreviation crosswalk: printed (author, title, locus) →
# [TLG work prefix, catalog citation], per locus scheme.
class DgeCitationsTest < Minitest::Test
  CITATIONS = Nabu::Adapters::DgeCitations
  G = "urn:cts:greekLit:"

  def resolve(author, title, scope) = CITATIONS.resolve(author: author, title: title, scope: scope)

  def test_title_only_homer_is_dotted_book_line
    assert_equal ["#{G}tlg0012.tlg001", "5.582"], resolve("", "Il.", "5.582")
    assert_equal ["#{G}tlg0012.tlg002", "14.485"], resolve("", "Od.", "14.485")
  end

  def test_author_only_historians_keep_the_printed_locus
    assert_equal ["#{G}tlg0016.tlg001", "1.46"], resolve("Hdt.", "", "1.46")
    assert_equal ["#{G}tlg0543.tlg001", "5.26.13"], resolve("Plb.", "", "5.26.13")
  end

  def test_chapter_cited_historians_anchor_at_the_chapters_first_section
    assert_equal ["#{G}tlg0003.tlg001", "1.20.1"], resolve("Th.", "", "1.20")
    assert_equal ["#{G}tlg0003.tlg001", "2.97.1"], resolve("Th.", "", "2.97.1"), "a cited section is kept"
  end

  def test_plato_drops_the_line_after_the_stephanus_section
    assert_equal ["#{G}tlg0059.tlg034", "892e"], resolve("Pl.", "Lg.", "892e")
    assert_equal ["#{G}tlg0059.tlg030", "309c"], resolve("Pl.", "R.", "309c3")
  end

  def test_aristotle_cites_the_bekker_column
    assert_equal ["#{G}tlg0086.tlg025", "985b"], resolve("Arist.", "Metaph.", "985b16")
    assert_equal ["#{G}tlg0086.tlg010", "1097a"], resolve("Arist.", "EN", "1097a18-22"), "a range cuts at its start"
  end

  def test_orators_pick_the_work_by_speech_number
    assert_equal ["#{G}tlg0014.tlg054", "9"], resolve("D.", "", "54.9")
    assert_equal ["#{G}tlg0010.tlg011", "140"], resolve("Isoc.", "", "4.140"), "Panegyricus = orat. 4 = tlg011"
    assert_equal ["#{G}tlg0028.tlg003", "2.10"], resolve("Antipho", "", "3.2.10")
    assert_equal [nil, nil], resolve("D.", "", "Ep.3"), "a locus without a speech number carries verbatim"
  end

  def test_numbered_works_split_on_the_leading_number
    assert_equal ["#{G}tlg0059.tlg013", "122c"], resolve("Pl.", "Alc.", "1.122c")
    assert_equal ["#{G}tlg0059.tlg014", "141a"], resolve("Pl.", "Alc.", "2.141a")
  end

  def test_theognis_continuous_lines_map_to_book_and_line
    assert_equal ["#{G}tlg0002.tlg001", "1.265"], resolve("Thgn.", "", "265")
    assert_equal ["#{G}tlg0002.tlg001", "2.1231"], resolve("Thgn.", "", "1231")
  end

  def test_a_locus_outside_the_scheme_keeps_the_work_without_a_citation
    assert_equal ["#{G}tlg0016.tlg001", nil], resolve("Hdt.", "", "s.u. Ἄβαι")
    assert_equal ["#{G}tlg0060.tlg001", "32.10.1"], resolve("D.S.", "", "32.10 (p.446)"),
                 "a trailing page note drops"
  end

  def test_unmapped_abbreviations_carry_verbatim
    assert_equal [nil, nil], resolve("Hsch.", "", "")
    assert_equal [nil, nil], resolve("", "IG", "92.718.11")
    assert_equal [nil, nil], resolve("Plu.", "", "2.686b")
  end
end
