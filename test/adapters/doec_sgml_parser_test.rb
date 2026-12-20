# frozen_string_literal: true

require "test_helper"

# DoecSgmlParser: the reader for one text of the Dictionary of Old English
# Corpus 2000 SGML release (TEI P3 in lowercase SGML, SDATA entities, an
# end-tagless <catref>). The corpus is research_private (no redistribution),
# so the real text files live only under the gitignored local/fixtures/doec/
# (tree/ mirrors the unpacked deposit zip; README with the recipe) and every
# case skips when they are absent.
class DoecSgmlParserTest < Minitest::Test
  SLUG = "doec"

  def parser = Nabu::Adapters::DoecSgmlParser.new

  def test_the_header_yields_the_cameron_number_titles_and_category
    wanderer = text("T00160")
    assert_equal "T00160", wanderer.text_id
    assert_equal "A3.6", wanderer.cameron
    assert_equal "Wan", wanderer.short_title
    assert_equal "Wan", wanderer.short_short_title
    assert_equal "Verse", wanderer.category
    assert_equal "The Wanderer", wanderer.title, "the bibl's opening words, before the editor"
    assert_equal ["Krapp and Dobbie 1936"], wanderer.editions
    assert_equal "Cited by line no. following ed.", wanderer.reference_system
    assert_equal "~8 KB, 44 citations", wanderer.extent
    assert_includes wanderer.bibl, "The Exeter Book"
  end

  def test_a_bibl_with_an_unattributed_author_still_yields_its_title
    rubrics = text("T08133")
    assert_equal "Rubrics and Directions for the Use of Forms of Service", rubrics.title
    assert_equal "Prose", rubrics.category
    assert_equal "Lit 5.3.5 (Ker)", rubrics.short_title
  end

  def test_segments_carry_the_sequence_the_citation_and_the_decoded_text
    segments = text("T00160").segments
    assert_equal 44, segments.size
    first = segments.first
    assert_equal ["T00160000100", 100, "1"], [first.id, first.sequence, first.ref]
    assert first.text.start_with?("Oft him anhaga are gebideð, metudes miltse, þeah þe he modcearig"), first.text
    assert_equal "Wyrd bið ful aręd.", segments[1].text, "&e; is e caudata"
    assert_equal %w[94 94], segments.select { |s| s.text.start_with?("Eala b") }.map(&:ref),
                 "two segments may share one citation"
  end

  def test_corrected_words_stay_in_the_text_and_ride_their_layer
    segment = text("T00160").segments.find { |s| s.sequence == 500 }
    assert_includes segment.text, "fæste binde, healde his hordcofan"
    assert_equal({ "corr" => ["healde"] }, segment.layers)
    refute segment.foreign_only
  end

  def test_rare_letters_decode_from_the_entity_table
    assert_includes text("T01660").segments.map(&:text).join(" "), "on ælde ƚ on gioge"
    assert text("T10070").segments.find { |s| s.ref == "11" }.text.start_with?("ꝥ wæs þæt mon")
    charter = text("T13680").segments
    assert_equal "Ceolnoð arc̄ episc̄ ðiss writo & festnię mid Cristes rodetacne.",
                 charter.find { |s| s.ref == "23" }.text
    assert_includes charter.find { |s| s.ref == "25" }.text, "prƀ aƀ"
  end

  def test_foreign_spans_and_wholly_foreign_segments
    gloss = text("T27090")
    assert_equal "Gloss", gloss.category
    first, second = gloss.segments
    assert_equal "giscerid.", first.text
    assert first.foreign_only, "every letter sits inside <foreign>"
    assert_equal "adminiculum fultum.", second.text
    assert_equal({ "foreign" => ["adminiculum"] }, second.layers)
    refute second.foreign_only
    assert_equal({ "foreign" => ["Missa pro temptatione carnis"] }, text("T08133").segments.first.layers)
  end

  def test_runic_text_is_transliterated_text_with_its_layer
    casket = text("T29180")
    assert_equal "E2", casket.cameron
    assert_equal "Auzon Casket (Franks Casket)", casket.title
    first = casket.segments.first
    assert_equal "Ægili.", first.text
    assert_equal({ "rune" => ["Ægili."] }, first.layers)
  end

  def test_an_undeclared_entity_is_a_parse_error
    source = read("T00160").sub("gebide&d;", "gebide&dh;")
    error = assert_raises(Nabu::ParseError) { parser.parse(source, label: "T00160") }
    assert_match(/undeclared entity &dh;/, error.message)
  end

  def test_a_tag_outside_the_inline_set_is_a_parse_error
    source = read("T00160").sub("<corr>healde</corr>", "<add>healde</add>")
    error = assert_raises(Nabu::ParseError) { parser.parse(source, label: "T00160") }
    assert_match(/<add> is not in the inline set/, error.message)
  end

  def test_text_outside_the_segments_is_a_parse_error
    source = read("T00160").sub("</s>\n<s id=\"T00160000200\"", "</s>\nstray\n<s id=\"T00160000200\"")
    error = assert_raises(Nabu::ParseError) { parser.parse(source, label: "T00160") }
    assert_match(/text outside the segments/, error.message)
  end

  private

  def read(name)
    skip "#{SLUG} local fixtures absent (no redistribution — bytes never in git)" unless
      Nabu::TestSupport.local_fixtures?(SLUG)

    File.read(File.join(Nabu::TestSupport.local_fixtures(SLUG), "tree", "sgml-corpus", "#{name}.sgml"),
              encoding: "UTF-8")
  end

  def text(name) = parser.parse(read(name), label: name)
end
