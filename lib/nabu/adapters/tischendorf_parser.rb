# frozen_string_literal: true

require_relative "source_read"

module Nabu
  module Adapters
    # Parser family "tischendorf-wpl": the word-per-line release of
    # Tischendorf's eighth edition with morphology (morphgnt/tischendorf-
    # data, word-per-line/<version>/Unicode/<BOOK>.txt). A standalone,
    # individually tested family the Tischendorf adapter composes.
    #
    # == The format (upstream README.txt, "Format")
    #
    # One word per line, CRLF-terminated, NFC UTF-8, space-separated:
    #
    #   3JO 1:1.1 C Ὁ Ὁ T-NSM 3588 ὁ ! ὁ
    #
    # book · chapter:verse.word · break ("." none, "P" paragraph, "C"
    # chapter) · the text as printed (kethiv, punctuation attached) · the
    # text as the editor thinks it should read (qere) · the Robinson
    # parsing (following the qere) · the Strong's number · the lemma after
    # Strong's dictionary, " ! ", the lemma after Friberg's ANLEX (either
    # may be several words). Anything else on a line is a ParseError.
    #
    # Words come in text order; a verse's words are contiguous. One verse
    # run may be printed twice: John 7:53–8:11 stands first in an
    # unaccented form and then in the accented one (split_repeats).
    class TischendorfParser
      Word = Data.define(:book, :chapter, :verse, :position, :boundary, :kethiv, :qere, :rmac, :strong,
                         :strongs_lemma, :lemma)
      Verse = Data.define(:chapter, :verse, :words) do
        def key = "#{chapter}.#{verse}"
        def text = words.map(&:kethiv).join(" ")
      end

      LINE = Regexp.new(
        '\A(?<book>\S+) (?<chapter>\d+):(?<verse>\d+)\.(?<position>\d+) (?<break>[.PC]) (?<kethiv>\S+) ' \
        '(?<qere>\S+) (?<rmac>\S+) (?<strong>\d+) (?<strongs_lemma>.+?) ! (?<lemma>.+)\z'
      )
      # A token's form drops punctuation; the elision mark belongs to it.
      NOT_WORD = /[^\p{L}\p{M}’ʼ]/

      def words(path)
        SourceRead.utf8_lines(path, label: "tischendorf").each_with_index.filter_map do |line, index|
          line = line.chomp
          next if line.strip.empty?

          match = LINE.match(line) ||
                  raise(ParseError, "#{path}:#{index + 1}: not a Tischendorf word line: #{line[0, 60].inspect}")
          word(match)
        end
      rescue ArgumentError => e
        raise ParseError, "#{path}: #{e.message}"
      end

      # The words grouped into verse runs, in file order.
      def verses(words)
        words.chunk_while { |a, b| a.chapter == b.chapter && a.verse == b.verse }.map do |run|
          Verse.new(chapter: run.first.chapter, verse: run.first.verse, words: run)
        end
      end

      # [main, first_form]: a verse printed twice keeps its LATER run in the
      # main text and gives its earlier run to the first form; a verse
      # printed more than twice is a ParseError.
      def split_repeats(verses)
        counts = verses.map(&:key).tally
        thrice = counts.find { |_, n| n > 2 }
        raise ParseError, "verse #{thrice[0]} is printed #{thrice[1]} times" if thrice

        seen = Hash.new(0)
        verses.partition do |verse|
          seen[verse.key] += 1
          counts[verse.key] == 1 || seen[verse.key] == 2
        end
      end

      def token(word)
        form = word.kethiv.gsub(NOT_WORD, "")
        qere = word.qere.gsub(NOT_WORD, "")
        token = { "form" => form }
        token["qere"] = qere unless qere == form
        token.merge!("rmac" => word.rmac, "strong" => "G#{word.strong}", "lemma" => word.lemma)
        token["strongs_lemma"] = word.strongs_lemma unless word.strongs_lemma == word.lemma
        token["break"] = word.boundary unless word.boundary == "."
        token
      end

      private

      def word(match)
        Word.new(book: match[:book], chapter: Integer(match[:chapter], 10), verse: Integer(match[:verse], 10),
                 position: Integer(match[:position], 10), boundary: match[:break],
                 kethiv: Normalize.nfc(match[:kethiv]), qere: Normalize.nfc(match[:qere]), rmac: match[:rmac],
                 strong: match[:strong], strongs_lemma: Normalize.nfc(match[:strongs_lemma].strip),
                 lemma: Normalize.nfc(match[:lemma].strip))
      end
    end
  end
end
