# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# The tischendorf-wpl parser family: morphgnt's word-per-line release of
# Tischendorf's eighth edition (word-per-line/2.8/Unicode/<BOOK>.txt),
# read against the real trimmed fixtures in test/fixtures/tischendorf/.
class TischendorfParserTest < Minitest::Test
  UNICODE = File.join(Nabu::TestSupport.fixtures("tischendorf"), "word-per-line", "2.8", "Unicode")

  def parser
    Nabu::Adapters::TischendorfParser.new
  end

  def test_a_line_reads_into_its_eight_fields
    word = parser.words(File.join(UNICODE, "3JO.txt")).first
    assert_equal ["3JO", 1, 1, 1, "C", "Ὁ", "Ὁ", "T-NSM", "3588", "ὁ", "ὁ"],
                 [word.book, word.chapter, word.verse, word.position, word.boundary, word.kethiv, word.qere,
                  word.rmac, word.strong, word.strongs_lemma, word.lemma]
  end

  def test_crlf_line_ends_never_reach_a_field
    words = parser.words(File.join(UNICODE, "3JO.txt"))
    assert(words.none? { |w| w.lemma.include?("\r") })
  end

  def test_verses_group_the_words_and_join_the_written_text
    verses = parser.verses(parser.words(File.join(UNICODE, "3JO.txt")))
    assert_equal 15, verses.size
    assert_equal "Ὁ πρεσβύτερος Γαΐῳ τῷ ἀγαπητῷ, ὃν ἐγὼ ἀγαπῶ ἐν ἀληθείᾳ.", verses.first.text
    assert_equal "1.1", verses.first.key
  end

  def test_a_repeated_run_of_verses_splits_off_as_the_first_form
    main, first_form = parser.split_repeats(parser.verses(parser.words(File.join(UNICODE, "JOH.txt"))))
    assert_equal %w[7.52 7.53 8.1 8.2 8.3 8.4 8.5 8.6 8.7 8.8 8.9 8.10 8.11 8.12], main.map(&:key)
    assert_equal %w[7.53 8.1 8.2 8.3 8.4 8.5 8.6 8.7 8.8 8.9 8.10 8.11], first_form.map(&:key)
    assert_equal "και επορευθησαν εκαστος εις τον οικον αυτου.", first_form.first.text
    assert_equal "καὶ ἐπορεύθη ἕκαστος εἰς τὸν οἶκον αὐτοῦ.", main[1].text
  end

  def test_a_verse_three_times_over_is_a_parse_error
    verse = parser.verses(parser.words(File.join(UNICODE, "3JO.txt"))).first
    other = parser.verses(parser.words(File.join(UNICODE, "3JO.txt")))[1]
    assert_raises(Nabu::ParseError) { parser.split_repeats([verse, other, verse, other, verse]) }
  end

  def test_tokens_keep_the_written_form_the_reading_tags_and_both_lemmas
    words = parser.words(File.join(UNICODE, "3JO.txt"))
    token = parser.token(words[4])
    assert_equal({ "form" => "ἀγαπητῷ", "rmac" => "A-DSM", "strong" => "G27", "lemma" => "ἀγαπητός" }, token)
    opener = parser.token(words.first)
    assert_equal "C", opener["break"], "a chapter or paragraph break rides the word that opens it"
  end

  def test_a_qere_differing_from_the_kethiv_is_kept
    line = "LU 3:35.4 . Ραγαῦ Ῥαγαῦ N-PRI 4466 Ῥαγαῦ ! Ῥαγαύ" # a real upstream line
    Dir.mktmpdir do |dir|
      path = File.join(dir, "LU.txt")
      File.write(path, "#{line}\r\n")
      token = parser.token(parser.words(path).first)
      assert_equal "Ραγαῦ", token["form"]
      assert_equal "Ῥαγαῦ", token["qere"]
      assert_equal %w[Ῥαγαύ Ῥαγαῦ], [token["lemma"], token["strongs_lemma"]],
                   "the Strong's-dictionary lemma rides only when it differs"
    end
  end

  def test_a_malformed_line_is_a_parse_error
    Dir.mktmpdir do |dir|
      path = File.join(dir, "MT.txt")
      File.write(path, "MT 1:1 Βίβλος\n")
      assert_raises(Nabu::ParseError) { parser.words(path) }
    end
  end
end
