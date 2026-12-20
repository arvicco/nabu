# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# The helsinki-cocoa parser family: the Helsinki Corpus of English Texts in
# its COCOA-coded plain-text edition. The pure surface rules are pinned on
# short quotations of real corpus lines (scholarly-citation size); the
# file-structure cases read the restricted sample under the gitignored
# local/fixtures/helsinki/ and skip when it is absent (the corpus may not be
# redistributed).
class HelsinkiCocoaParserTest < Minitest::Test
  PARSER = Nabu::Adapters::HelsinkiCocoaParser

  # --- the surface (runs without bytes) -------------------------------------------

  def test_letter_codes_decode
    assert_equal ["Ic Oswulf aldormonn mid Godes gæfe ond Beornðryð min", []],
                 PARSER.surface(["Ic Oswulf aldormonn mid Godes g+afe ond Beorn+dry+d min"])
    assert_equal "þe wynde of", PARSER.surface(["+te wynde of"]).first
    assert_equal "Þæt doð þa wyrten", PARSER.surface(["+T+at do+d +ta wyrten"]).first
    assert_equal "ȝe ę £ Ȝ Ð Æ", PARSER.decode("+ge +e +L +G +D +A")
  end

  def test_a_standalone_tt_is_the_crossed_thorn_and_inside_a_word_thorn_and_t
    assert_equal "swa deope, ꝥ uneaðe man", PARSER.surface(["swa deope, +tt unea+de man"]).first
    assert_equal "cweþt riþt Ꝥ", PARSER.decode("cwe+tt ri+tt +TT")
  end

  def test_comments_leave_the_surface_and_are_returned
    text, comments = PARSER.surface(["faestna in Cristes rode tacne", "[^THE LISTS OF NAMES OMITTED^]"])
    assert_equal "faestna in Cristes rode tacne", text
    assert_equal ["THE LISTS OF NAMES OMITTED"], comments
    text, comments = PARSER.surface(["[} [\\CAEDMON'S HYMN", "NORTHUMBRIAN VERSION\\] }]"])
    assert_equal "", text, "a heading holding only an editor's comment leaves nothing"
    assert_equal ["CAEDMON'S HYMN NORTHUMBRIAN VERSION"], comments
  end

  def test_text_levels_keep_their_text_and_lose_their_brackets
    assert_equal "In nomine Domini. Ego Berchtwulf cyning",
                 PARSER.surface(["   (\\In nomine Domini. Ego\\) Berchtwulf cyning"]).first
    assert_equal "unhlisse & his ðaere", PARSER.surface(["[{unhlisse{] & his +daere"]).first
  end

  def test_superscript_and_continuation_marks_leave_accent_and_abbreviation_stay
    assert_equal "of Woodstok the xijth. day", PARSER.surface(["of Woodstok the xij=th=. day"]).first
    assert_equal "swa deope, ꝥ hit gewurðeð.",
                 PARSER.surface(["swa deope, +tt hit      #", "gewur+de+d."]).first
    assert_equal "of vanyte` and", PARSER.surface(["of vanyte` and"]).first
    assert_equal "arc~ episc~", PARSER.surface(["(\\arc~ episc~\\)"]).first
  end

  def test_undefined_codes_are_counted
    assert_equal({ "+E" => 1 }, PARSER.undefined_codes(["+Euan", "þæt"]))
    assert_empty PARSER.undefined_codes([PARSER.decode("+t+at")])
  end

  # --- the file (data-bearing) ------------------------------------------------------

  def test_texts_are_identifiers_within_their_files_in_order
    require_fixtures!
    assert_equal([%w[CODOCU1 HARM3], %w[CODOCU1 HARM1], %w[CONORTHU CAEDMON], %w[CONORTHU BEDEDS],
                  %w[COBLICK BLICK2], %w[COAELHOM AELFR2/8], %w[CMVESHOM VESPD33], %w[CMCTPROS CTMEL],
                  %w[CMROLLBE BEE], %w[CEOFFIC1 HENRY]], texts.map { |t| [t.file, t.abbr] })
  end

  def test_a_header_is_read_item_by_item
    require_fixtures!
    header = text("HARM3").headers.first
    assert_equal "O1 XX DOC HARM3", header.fetch("Q")
    assert_equal({ "N" => "DOC HARM 3", "C" => "O1", "D" => "AM", "V" => "PROSE", "T" => "DOCUM", "K" => "CONTEMP" },
                 header.slice("N", "C", "D", "V", "T", "K"))
    assert_equal "X", header.fetch("Z")
    assert_equal "M3", text("CTMEL").headers.last.fetch("C"), "a trailing blank after the item is not the value"
  end

  def test_a_repeated_header_continues_its_text
    require_fixtures!
    henry = text("HENRY")
    assert_equal(["LET TO SURREY", "LET TO CITIZENS"], henry.headers.map { |h| h.fetch("N") })
    assert_equal %w[I,236 I,239 I,239], henry.segments.map(&:page)
    assert_equal(%w[FICTION PHILOSOPHY], text("CTMEL").headers.map { |h| h.fetch("T") })
  end

  def test_segments_carry_page_line_and_sample
    require_fixtures!
    segments = text("HARM3").segments
    assert_equal([[nil, nil, "X"], [nil, nil, "1"], %w[5 1 1], ["6", nil, "1"], %w[6 6 1],
                  %w[6 8 1], %w[6 11 1]], segments.map { |s| [s.page, s.line, s.sample] })
    assert_equal ["2"], text("HARM1").segments.map(&:sample).uniq, "a sample marker before a text's header"
  end

  def test_a_stray_header_item_is_a_parse_error
    Dir.mktmpdir do |dir|
      path = File.join(dir, "hki1477.txt")
      File.write(path, "<B CODOCU1>\n<Q O1 XX DOC HARM3>\n<C O1>\n\n<D AM>\n")
      error = assert_raises(Nabu::ParseError) { PARSER.new.texts(path) }
      assert_match(/line 5: <D> outside a text header/, error.message)
    end
  end

  private

  def require_fixtures!
    return if Nabu::TestSupport.local_fixtures?("helsinki")

    skip "helsinki local fixtures absent (OTA Academic Use: no redistribution — bytes never in git)"
  end

  def texts = PARSER.new.texts(File.join(Nabu::TestSupport.local_fixtures("helsinki"), "tree", "hki1477.txt"))

  def text(abbr) = texts.find { |t| t.abbr == abbr } || flunk("no text #{abbr}")
end
