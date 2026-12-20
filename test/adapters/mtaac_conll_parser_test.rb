# frozen_string_literal: true

require "test_helper"

# Nabu::Adapters::MtaacConllParser: the MTAAC morphology CoNLL family —
# one text per file, words grouped into tablet lines, the C-ATF forms
# folded to Unicode ATF, the lexical base of the segmentation as the
# lemma (two conventions), SEGM and XPOSTAG verbatim. Fixtures: whole real
# files, test/fixtures/mtaac/README.md.
class MtaacConllParserTest < Minitest::Test
  PARSER = Nabu::Adapters::MtaacConllParser
  FIXTURES = Nabu::TestSupport.fixtures("mtaac")

  def parse(relative, convention: :manual)
    PARSER.new.parse_file(File.join(FIXTURES, "morph", relative), convention: convention)
  end

  def word(text, line_id, form)
    line = text.lines.find { _1.id == line_id } || flunk("no line #{line_id}")
    line.tokens.find { _1["atf"] == form } || flunk("no word #{form} on #{line_id}")
  end

  # -- the text and its lines -------------------------------------------------------

  def test_words_group_into_tablet_lines_in_file_order
    text = parse("to_dict/P100065.conll")
    assert_equal "P100065", text.id
    assert_equal %w[o.1 o.2 o.3 o.4 o.5 o.6 o.7 r.1 r.2 r.3 r.4 r.5 r.6 r.7 r.8 s1.1 s1.2 s1.3],
                 text.lines.map(&:id)
    assert_equal 3, text.lines.first.tokens.size
  end

  def test_the_line_text_reads_in_unicode_atf_like_the_oracc_edition_of_the_tablet
    lines = parse("to_dict/P100065.conll").lines.to_h { [_1.id, PARSER.text(_1.tokens)] }
    assert_equal "1(u) gin₂ ku₃-babbar", lines["o.1"]
    assert_equal "iti min-eš₃-ta", lines["o.2"]
    assert_equal "u₄ 5(diš)-am₃ zal-la", lines["o.3"]
    assert_equal "mu {d}i-bi₂-{d}suen lugal", lines["r.8"]
  end

  def test_the_upstream_spelling_rides_each_word_verbatim
    token = word(parse("to_dict/P100065.conll"), "o.2", "min-esz3-ta")
    assert_equal "min-eš₃-ta", token["form"]
    assert_equal "Minesz[1]-ta", token["segm"]
    assert_equal "MN.ABL", token["xpos"]
  end

  # -- the lemma -----------------------------------------------------------------------

  def test_the_manual_lemma_is_the_last_segment_before_the_guide_word
    text = parse("to_dict/P100065.conll")
    assert_equal({ "lemma" => "kugbabbar", "gw" => "silver" },
                 word(text, "o.1", "ku3-babbar").slice("lemma", "gw"))
    assert_equal({ "lemma" => "dug", "gw" => "speak" }, word(text, "o.6", "bi2-in-du11").slice("lemma", "gw"))
    assert_equal({ "lemma" => "la", "gw" => "weigh" }, word(text, "o.5", "in-la2-e-a").slice("lemma", "gw"))
    assert_equal({ "lemma" => "Mineš", "gw" => "1" }, word(text, "o.2", "min-esz3-ta").slice("lemma", "gw"),
                 "the base folds like the form (the Oracc citation form)")
  end

  def test_the_etcsri_lemma_is_the_whole_transliterated_stem
    text = parse("external/P216736.conll", convention: :etcsri)
    assert_equal "da-da", word(text, "a.1", "da-da")["lemma"]
    assert_equal "ensi₂", word(text, "a.2", "ensi2")["lemma"]
    assert_equal "us₂", word(text, "a.10", "bi2-in-us2")["lemma"]
    assert_equal "transcription: CDLI (P216736), annotation: ETCSRI (Q001444)", text.source_note
  end

  def test_a_broken_word_keeps_its_form_and_mints_no_lemma
    token = word(parse("to_dict/P100188.conll"), "o.1", "x")
    assert_equal({ "form" => "x", "atf" => "x", "segm" => "_[_]" }, token)
  end

  def test_a_shifted_segmentation_cell_mints_no_lemma_and_stays_verbatim
    token = word(parse("to_dict/P101791.conll"), "o.1", "dub-ba")
    refute token.key?("lemma")
    assert_equal "[dub-ba]", token["segm"]
    assert_equal "dub[tablet]-ak", token["xpos"]
  end

  def test_lexical_reads_the_first_lexical_base_and_skips_morpheme_slots
    assert_equal %w[la weigh], PARSER.lexical("nu-[b]-la[weigh][-e][-a]", convention: :manual)
    assert_equal ["igi4(disz)", "one"], PARSER.lexical("igi4(disz)[one]gal[fraction]", convention: :manual)
    assert_equal %w[_ _], PARSER.lexical("_[_]", convention: :manual)
    assert_nil PARSER.lexical("[dub-ba]", convention: :manual)
    assert_equal %w[ad-us2 plank], PARSER.lexical("ad-us2[plank]", convention: :etcsri)
  end

  # -- upstream quirks -------------------------------------------------------------------

  def test_crlf_line_ends_and_stray_header_whitespace_parse_like_clean_files
    crlf = parse("to_dict/P101791.conll")
    assert_equal "P101791", crlf.id
    assert_equal "N", word(crlf, "o.4", "iti")["xpos"], "the CRLF line's last cell is clean"
    assert_equal "iti ezem-{d}me-ki-gal₂-še₃", PARSER.text(crlf.lines.find { _1.id == "o.5" }.tokens)
    refute(crlf.lines.flat_map(&:tokens).any? { |token| token.values.any? { _1.include?("\r") } })
    assert_equal "P102295", parse("to_dict/P102295.conll").id, "a leading space before #new_text"
    assert_equal "P100188", parse("to_dict/P100188.conll").id, "trailing tabs after the id"
  end

  def test_an_all_underscore_row_is_no_word_and_no_line
    text = parse("to_dict/P100723.conll")
    assert_equal %w[o.1 o.2 o.3 o.4], text.lines.map(&:id).first(4)
    assert_equal 4, text.lines.find { _1.id == "o.2" }.tokens.size
    refute(text.lines.any? { _1.id == "_" })
  end

  def test_an_unknown_convention_is_refused
    assert_raises(ArgumentError) { parse("to_dict/P100065.conll", convention: :oracc) }
  end
end
