# frozen_string_literal: true

require "test_helper"
require "stringio"

# Nabu::Adapters::SlashPosParser — the `slash-pos` family: running lines of
# `form/TAG` tokens with `<utt>` sentence boundaries, the shape of the
# Marburg Jesus College MS 119 deposit (censused over all 16 files,
# 2026-12-24: 70,959 tokens, 62,254 `form/TAG`, 8,703 `form//TAG`, 414
# `#`-emended, one tag-less token, one `<utt` missing its `>`, nine U+0004
# bytes before words).
class SlashPosParserTest < Minitest::Test
  URN = "urn:nabu:llyfr-ancr:test"

  def parse(text)
    Nabu::Adapters::SlashPosParser.new.parse(StringIO.new(text), urn: URN, language: "wlm")
  end

  def test_utt_blocks_become_passages_with_form_and_pos_tokens
    document = parse("Ac/CONJ enw/N y/D vorwyn/N oed/BEAI-3SG veir/NPR ./PUNC <utt>\n" \
                     "henpych/VBPS-2SG gwell/ADJR <utt>\n")
    assert_equal 2, document.passages.size
    first = document.passages.first
    assert_equal "#{URN}:utt-1", first.urn
    assert_equal "Ac enw y vorwyn oed veir .", first.text
    assert_equal({ "form" => "Ac", "pos" => "CONJ" }, first.annotations.fetch("tokens").first)
    assert_equal({ "form" => ".", "pos" => "PUNC" }, first.annotations.fetch("tokens").last)
    assert_equal "#{URN}:utt-2", document.passages.last.urn
  end

  def test_a_sentence_runs_across_a_line_break_until_its_utt
    # Beuno lines 218-219 verbatim: the line ends with no <utt>, the
    # sentence closes on the next line.
    document = parse("Ac/CONJ yn/P y/D lle/N tynnv/VN cledyf/N \n" \
                     "a/CONJ dwyn/VN ruthyr/N idaw/P-3SGM ./PUNC <utt>\n")
    assert_equal 1, document.passages.size
    assert_equal "Ac yn y lle tynnv cledyf a dwyn ruthyr idaw .", document.passages.first.text
  end

  def test_double_slash_tokens_keep_their_raw_spelling
    document = parse("Pvmp//NUM rinwed//N offerenn/N <utt>\n")
    tokens = document.passages.first.annotations.fetch("tokens")
    assert_equal({ "form" => "Pvmp", "pos" => "NUM", "raw" => "Pvmp//NUM" }, tokens[0])
    assert_equal({ "form" => "offerenn", "pos" => "N" }, tokens[2],
                 "a plain form/TAG carries no raw key")
  end

  def test_hash_marks_an_emendation_and_leaves_the_text
    document = parse("madev//VN dy/PRO-G #van//ADJ pechodev//NPL <utt>\n")
    passage = document.passages.first
    assert_equal "madev dy van pechodev", passage.text
    assert_equal({ "form" => "van", "pos" => "ADJ", "emended" => true, "raw" => "#van//ADJ" },
                 passage.annotations.fetch("tokens")[2])
  end

  def test_the_tagless_token_is_form_only
    # Lucidar line 689 verbatim: "#dywedir" carries no tag.
    document = parse("Ef/PROX #a/PCL #dywedir am/P drwc/ADJ ./PUNC nat/PCL-NEG dim/Q ./PUNC <utt>\n")
    tokens = document.passages.first.annotations.fetch("tokens")
    assert_equal({ "form" => "a", "pos" => "PCL", "emended" => true }, tokens[1])
    assert_equal({ "form" => "dywedir", "emended" => true }, tokens[2], "no invented pos")
  end

  def test_the_utt_missing_its_bracket_is_still_a_boundary
    # Beuno line 232 ends "<utt " — the deposit's one damaged marker.
    document = parse("lletty/N y/P bellynnic/ADJ ./PUNC <utt \nDuw/N <utt>\n")
    assert_equal ["lletty y bellynnic .", "Duw"], document.passages.map(&:text)
  end

  def test_control_bytes_leave_form_and_text_and_ride_raw
    # Trindod line 1 opens with U+0004 before the rubricated initial.
    document = parse("\u0004DAngos//VN py/WD wed/N <utt>\r\n")
    passage = document.passages.first
    assert_equal "DAngos py wed", passage.text
    assert_equal({ "form" => "DAngos", "pos" => "VN", "raw" => "\u0004DAngos//VN" },
                 passage.annotations.fetch("tokens").first)
  end

  def test_a_trailing_block_without_utt_mints_and_empty_blocks_do_not
    document = parse("<utt>\na/CONJ <utt>\n<utt>\n\r\nb/N c/N\n")
    assert_equal ["a", "b c"], document.passages.map(&:text)
    assert_equal ["#{URN}:utt-1", "#{URN}:utt-2"], document.passages.map(&:urn)
  end

  def test_a_file_without_tokens_is_a_parse_error
    assert_raises(Nabu::ParseError) { parse("<utt>\n\n") }
  end
end
