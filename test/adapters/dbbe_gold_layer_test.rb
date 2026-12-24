# frozen_string_literal: true

require "test_helper"

module Adapters
  # Nabu::Adapters::DbbeGoldLayer — the DBBE gold standard's tokens joined
  # onto the held occurrence verses by their words (no shared id). Real
  # rows: the fixture TSV is a trim of upstream's file (README), the verses
  # come from the dbbe fixture archive, whose occurrence 17332 is one of
  # the epigrams the gold sample annotates.
  class DbbeGoldLayerTest < Minitest::Test
    GOLD = File.join(Nabu::TestSupport.fixtures("dbbe-gold"), "lingAnn_GS_medievalGreek.tsv")
    ARCHIVE = File.join(Nabu::TestSupport.fixtures("dbbe"), "dbbe_archive.sqlite")

    def rows = Nabu::Adapters::DbbeGoldLayer.read(GOLD)

    def verses = Nabu::Adapters::DbbeSqliteReader.new(ARCHIVE).verses_by_occurrence

    def layer(verse_map = verses) = Nabu::Adapters::DbbeGoldLayer.new(rows: rows, verses: verse_map)

    def test_read_takes_three_columns_and_unwraps_the_quoted_comma
      read = rows
      assert_equal 151, read.size
      assert_equal ["Αἶνος", "n-----mn-", "αἶνος"], read.first.to_h.values
      comma = read.find { |row| row.postag == "u--------" && row.form == "," }
      refute_nil comma, "upstream writes a comma as \",\" — a CSV quoting, unwrapped"
      assert_equal ",", comma.lemma
      refute(read.any? { |row| row.form.include?('"') })
    end

    def test_a_short_line_is_a_parse_error_naming_the_line
      Dir.mktmpdir do |dir|
        path = File.join(dir, "bad.tsv")
        File.write(path, "Αἶνος\tn-----mn-\n")
        error = assert_raises(Nabu::ParseError) { Nabu::Adapters::DbbeGoldLayer.read(path) }
        assert_match(/bad\.tsv:1/, error.message)
      end
    end

    def test_occurrence_17332_takes_the_gold_tokens_verse_by_verse
      tokens = layer.tokens_for(17_332, 1)
      assert_equal(%w[τὸν ἰκέτην σου τόνδε χριστε καὶ λάτριν ·], tokens.map { |token| token["form"] })
      assert_equal({ "form" => "ἰκέτην", "postag" => "n-s---ma-", "lemma" => "οἰκέτης" }, tokens[1])
      assert_equal({ "form" => "·", "postag" => "u--------" }, tokens.last, "punctuation carries no lemma")
    end

    def test_the_verses_own_framing_punctuation_is_taken_and_never_given_twice
      built = layer
      assert_equal(%w[- ὀ ἀπόστολος λέγει -], built.tokens_for(17_332, 0).map { |token| token["form"] })
      assert_equal(%w[- ὀ απόστολος -], built.tokens_for(17_332, 8).map { |token| token["form"] })
      assert_equal %w[ὀυκ ἀστοχήσει μάρκε τῶν ἠτημένων], built.tokens_for(17_332, 16).map { |token| token["form"] },
                   "the closing verse has no mark in its text, so upstream's next \"+\" stays out"
    end

    def test_one_word_and_blank_verses_take_nothing
      built = layer
      assert_nil built.tokens_for(17_332, 3), "\"- χ(ριστὸς) -\" has one word — too short to match safely"
      assert_nil built.tokens_for(17_332, 6), "the blank verse row is a gap"
    end

    def test_a_chain_two_occurrences_hold_alike_is_ambiguous_and_attaches_nowhere
      map = verses
      map[99_999] = map.fetch(17_332)
      built = layer(map)
      assert_nil built.tokens_for(17_332, 1)
      assert_nil built.tokens_for(99_999, 1)
      assert_operator built.census.ambiguous_chains, :>, 0
      assert_equal 0, built.census.resolved_words
    end

    def test_census_counts_words_matched_and_resolved
      census = layer.census
      assert_equal 1, census.occurrences
      assert_equal census.matched_words, census.resolved_words
      assert_operator census.words, :>, census.matched_words, "the trim's first epigram is not in the fixture archive"
      assert_equal 0, census.ambiguous_chains
    end
  end
end
