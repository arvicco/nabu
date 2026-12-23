# frozen_string_literal: true

require "test_helper"
require "tmpdir"

module Adapters
  # The omagyar-tsv family over real rmkinput files (test/fixtures/omagyar).
  class OmagyarTsvParserTest < Minitest::Test
    FIXTURES = Nabu::TestSupport.fixtures("omagyar")

    def parse(rel) = Nabu::Adapters::OmagyarTsvParser.new.parse(File.join(FIXTURES, rel))

    def test_the_locus_header_names_the_leading_columns
      assert_equal ["sor"], parse("kisebbek/HB/rmkinput").locus_names
      assert_equal %w[versszak sor], parse("kisebbek/Cant/rmkinput").locus_names
      assert_equal %w[oldal könyv_fejezet vers], parse("bibliak/Karoli/rmkinput").locus_names
      assert_equal %w[sorszám keletkezés cím], parse("kisebbek/Level/rmkinput").locus_names
    end

    def test_blank_lines_break_sentences_and_columns_map_to_fields
      result = parse("kisebbek/HB/rmkinput")
      first = result.sentences.first
      assert_equal %w[Latiatuc feleym zumtuchel], first.map(&:orig).reject(&:empty?)
      assert_equal %w[látjátok feleim szemetekkel ,], first.map(&:norm)
      assert_equal ["1"], first.first.loci
      isa = result.sentences[2].first
      assert_equal "ýſa", isa.orig
      assert_equal "biza", isa.interp, "the interpretation column"
    end

    def test_editor_punctuation_has_no_original_form
      comma = parse("kisebbek/HB/rmkinput").sentences.first.last
      assert_equal "", comma.orig
      assert_equal ",", comma.norm
    end

    def test_a_row_with_neither_form_is_dropped
      words = parse("bibliak/Heltai/rmkinput").sentences.flatten
      assert(words.none? { |t| t.loci[1] == "," }, "the stray locus-only row of Lk 9:10 yields nothing")
    end

    def test_the_letters_file_has_no_sentence_breaks
      result = parse("kisebbek/Level/rmkinput")
      assert_equal 1, result.sentences.size
      assert_equal %w[1 2 3], result.sentences.first.map { |t| t.loci[0] }.uniq
    end

    def test_a_missing_header_or_bad_bytes_are_parse_errors
      Dir.mktmpdir do |dir|
        path = File.join(dir, "rmkinput")
        File.write(path, "1\tLatiatuc\tlátjátok\n")
        assert_raises(Nabu::ParseError) { Nabu::Adapters::OmagyarTsvParser.new.parse(path) }
        File.binwrite(path, "@locus = 1 sor\n1\t\xFF\tx\n".b)
        assert_raises(Nabu::ParseError) { Nabu::Adapters::OmagyarTsvParser.new.parse(path) }
      end
    end
  end
end
