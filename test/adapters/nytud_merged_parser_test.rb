# frozen_string_literal: true

require "test_helper"
require "tmpdir"

module Adapters
  # The nytud-merged parser family: the Budapest institute's
  # sentence-aligned "merged" files — one block per sentence, every line
  # of a block opening with the sentence number, one line per layer in a
  # fixed order, blocks parted by a blank line.
  class NytudMergedParserTest < Minitest::Test
    FIXTURES = Nabu::TestSupport.fixtures("nytud-uralic")
    P = Nabu::Adapters::NytudMergedParser

    def parse(path, layers) = P.new(layers: layers).sentences(path)

    def fixture(collection, name) = File.join(FIXTURES, "canonical", collection, name)

    def with_file(content)
      Dir.mktmpdir do |dir|
        path = File.join(dir, "x_merged.txt")
        File.write(path, content)
        yield path
      end
    end

    def test_blocks_become_sentences_with_named_layers
      sentences = parse(fixture("munkacsi", "munkacsiIII4_merged.txt"),
                        %w[ipa transcription cyrillic translation_en translation_hu])
      assert_equal 10, sentences.size
      first = sentences.first
      assert_equal "1", first.number
      assert_equal "ki̊šno-murtlän śɵli̊kez.", first.layers["transcription"]
      assert_equal "кышно муртлэн сьӧлыкез.", first.layers["cyrillic"]
      assert_equal "the women's sin.", first.layers["translation_en"]
      assert_equal "Az asszonynak bűne.", first.layers["translation_hu"]
    end

    def test_a_number_with_a_trailing_full_stop_is_the_same_sentence
      sentences = parse(fixture("steinitz", "steinitz4_merged.txt"),
                        %w[ipa transcription transliteration translation_en translation_hu translation_de])
      forty_one = sentences.find { |s| s.number == "41" }
      assert forty_one.layers["translation_en"].start_with?("They called for kaj's wife")
      assert_equal 42, sentences.size
    end

    def test_numbering_may_start_at_zero
      sentences = parse(fixture("lehtisalo", "lehtisalo7_merged.txt"),
                        %w[ipa transcription transliteration cyrillic translation_en translation_hu translation_de])
      assert_equal "0", sentences.first.number
    end

    def test_a_block_with_the_wrong_line_count_is_a_parse_error
      with_file("1 a\n1 b\n\n2 c\n\n") do |path|
        error = assert_raises(Nabu::ParseError) { parse(path, %w[x y]) }
        assert_match(/sentence 2.*1 line.*2 layers/, error.message)
      end
    end

    def test_a_block_without_a_majority_number_is_a_parse_error
      with_file("1 a\n2 b\n\n") do |path|
        assert_raises(Nabu::ParseError) { parse(path, %w[x y]) }
      end
    end

    def test_a_minority_misprinted_number_keeps_its_block_and_is_reported
      # Steinitz's text 1, sentence 151: the English line prints "152".
      with_file("151 a\n151 b\n152 c\n151 d\n\n152 e\n152 f\n152 g\n152 h\n\n") do |path|
        first, second = parse(path, %w[w x y z])
        assert_equal "151", first.number
        assert_equal "c", first.layers["y"]
        assert_equal({ "y" => "152" }, first.misnumbered)
        assert_equal "152", second.number
        assert_empty second.misnumbered
      end
    end

    def test_a_repeated_number_is_a_parse_error
      with_file("1 a\n\n1 b\n\n") do |path|
        assert_raises(Nabu::ParseError) { parse(path, %w[x]) }
      end
    end

    def test_an_empty_layer_line_reads_as_nil
      with_file("1 a\n1 \n\n") do |path|
        assert_nil parse(path, %w[x y]).first.layers["y"]
      end
    end

    def test_malformed_utf8_is_a_parse_error
      with_file("1 \xFF\n\n".b) do |path|
        assert_raises(Nabu::ParseError) { parse(path, %w[x]) }
      end
    end
  end
end
