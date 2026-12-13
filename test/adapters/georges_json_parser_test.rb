# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# The georges-json parser family against the trimmed-real Georges part
# files (byte-verbatim elements inside the real envelope head/trailer).
class GeorgesJsonParserTest < Minitest::Test
  FIXTURES = Nabu::TestSupport.fixtures("georges")
  TEIL1 = File.join(FIXTURES, "georges_teil1.json")
  TEIL4 = File.join(FIXTURES, "georges_teil4.json")

  def parser = Nabu::Adapters::GeorgesJsonParser.new

  def entries(path) = parser.each_entry(path).to_a

  def entry(path, id) = entries(path).find { |e| e.entry_id == id }

  def test_the_envelope_names_its_part
    assert_equal Nabu::Adapters::GeorgesJsonParser::Envelope.new(teil: 1, teile: 4), parser.envelope(TEIL1)
    assert_equal 4, parser.envelope(TEIL4).teil
  end

  def test_entries_stream_in_file_order_under_upstream_ids
    assert_equal %w[georges_000001 georges_000002 georges_001785 georges_002702 georges_008993],
                 entries(TEIL1).map(&:entry_id)
    assert_equal %w[georges_043866 georges_054289], entries(TEIL4).map(&:entry_id)
  end

  def test_the_homograph_key_stays_raw_and_the_headword_is_clean
    a = entry(TEIL1, "georges_000001")
    assert_equal "A [1]", a.key_raw
    assert_equal "A", a.headword
    assert_equal "a", a.headword_folded
    assert_equal "lat", a.language
  end

  def test_virtus_reads_with_its_german_article
    virtus = entry(TEIL4, "georges_054289")
    assert_equal "virtus", virtus.headword
    assert_equal "uirtus", virtus.headword_folded
    assert virtus.body.start_with?("virtūs, ūtis, f. (vir), ganz wie ἀρετή, eig. die Mannheit,"), virtus.body[0, 80]
    assert_includes virtus.body, "die Tüchtigkeit, Tauglichkeit, Vorzüglichkeit, Tugend,"
    assert_nil virtus.gloss, "no gloss is guessed out of Zeno's italics"
  end

  # A tag abutting a word ("salutaris<i>bei</i>") opens a space; spaces
  # before punctuation close.
  def test_markup_strips_to_readable_text
    a = entry(TEIL1, "georges_000001")
    assert a.body.start_with?("1. A, a, der erste Buchstabe des lateinischen Alphabets.")
    assert_includes a.body, "littera salutaris bei Cic. Mil. 15."
    refute_match(/<|&[a-z]+;/, a.body)
  end

  def test_paragraphs_become_lines
    cervicosus = entry(TEIL1, "georges_008993")
    assert_equal ["cervīcōsus, a, um (cervix), halsstarrig, Eccl.;", "vgl. Gloss. ›cervicosus, αυχένιος‹."],
                 cervicosus.body.lines(chomp: true)
  end

  # Aglaïe's Greek etymon is printed with U+1FD3 (iota with dialytika and
  # oxia), whose NFC form is U+0390; the boundary composes it.
  def test_non_nfc_upstream_is_composed_at_the_boundary
    raw = File.binread(TEIL1).force_encoding(Encoding::UTF_8)
    assert_includes raw, "\u1FD3"
    aglaie = entry(TEIL1, "georges_001785")
    assert_equal "Aglaïe", aglaie.headword
    assert_includes aglaie.body, "(Ἀγλα\u0390α u. Ἀγλα\u0390η, festlicher Glanz)"
    assert aglaie.body.unicode_normalized?(:nfc)
  end

  def test_a_damaged_part_is_a_parse_error
    Dir.mktmpdir do |dir|
      truncated = File.join(dir, "georges_teil1.json")
      File.binwrite(truncated, File.binread(TEIL1).byteslice(0, 3000))
      assert_raises(Nabu::ParseError) { entries(truncated) }

      headless = File.join(dir, "georges_teil2.json")
      File.binwrite(headless, '[{"id": "x"}]')
      assert_raises(Nabu::ParseError) { entries(headless) }
    end
  end
end
