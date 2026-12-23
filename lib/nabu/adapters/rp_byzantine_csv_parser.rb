# frozen_string_literal: true

require "csv"
require_relative "source_read"

module Nabu
  module Adapters
    # Parser family "rp-byzantine-csv": the generated Unicode CSV views of
    # the Robinson–Pierpont Byzantine text (byztxt/byzantine-majority-text,
    # editions/<edition>/csv/). A standalone, individually tested family the
    # RpByzantine adapter composes.
    #
    # == The three views read
    #
    # Every view is one CSV per book with the header "chapter,verse,text",
    # one row per verse, verses in canonical order:
    #
    # - accented/no-variants — the running text, accented and punctuated.
    #   Upstream's paragraph mark ¶ stands inline before the word that opens
    #   a paragraph (mostly verse-initial, sometimes mid-verse); it is kept
    #   verbatim. Verses the edition does not print (Luke 17:36, Acts 8:37,
    #   15:34, 24:7) are explicit rows with an empty text.
    # - accented/with-variants — the same text with the edition's variant
    #   notes inline in braces after the words they concern:
    #   "{NA Βοὸζ ἐκ > Βόες ἐκ }" (the Nestle–Aland reading), "{Byz …}"
    #   (another Byzantine reading), "{NA27 …}". Read for the notes only.
    # - strongs/with-parsing — the unaccented words, each followed by its
    #   Strong's number and its Robinson parsing in braces
    #   ("ο 3588 {T-NSM}"); an ambiguous form carries two number/parsing
    #   pairs ("πρωτον 4412 {ADV-S} 4413 {A-ASN-S}", upstream's
    #   CONVENTIONS.md: alternatives, either applicable).
    class RpByzantineCsvParser
      Verse = Data.define(:chapter, :verse, :text) do
        def key = "#{chapter}.#{verse}"
      end

      HEADER = %w[chapter verse text].freeze
      NOTE = /\{([^{}]*)\}/
      NUMBER = /\A\d+\z/
      TAG = /\A\{([^{}\s]+)\}\z/
      # A token's form drops punctuation and the paragraph mark; the
      # elision mark (’, ʼ) belongs to the word.
      NOT_WORD = /[^\p{L}\p{M}’ʼ]/

      # The verse rows of one view, in file order (text "" for an empty
      # record).
      def verses(path)
        rows(path).map do |chapter, verse, text|
          Verse.new(chapter: chapter, verse: verse, text: Normalize.nfc(text.strip))
        end
      end

      # {"C.V" => [note, …]} from the with-variants view: each braced note's
      # content, stripped, verbatim.
      def apparatus(path)
        rows(path).each_with_object({}) do |(chapter, verse, text), notes|
          found = text.scan(NOTE).map { |(note)| Normalize.nfc(note.strip) }.reject(&:empty?)
          notes["#{chapter}.#{verse}"] = found unless found.empty?
        end
      end

      # {"C.V" => [{form:, pairs: [[strong, rmac], …]}, …]} from the
      # strongs/with-parsing view. A number or parsing without a word, or a
      # word without a pair, is a ParseError (upstream drift).
      def analyses(path)
        rows(path).each_with_object({}) do |(chapter, verse, text), out|
          words = words(text, label: "#{path} #{chapter}:#{verse}")
          out["#{chapter}.#{verse}"] = words unless words.empty?
        end
      end

      # The verse's tokens: the accented words of +text+ paired by position
      # with the tagged +words+. nil when the counts differ (the tokens are
      # then left off — never paired by guess).
      def tokens(text, words)
        accented = text.split.map { |w| w.gsub(NOT_WORD, "") }.reject(&:empty?)
        return nil unless accented.size == words.size

        accented.zip(words).map do |form, word|
          (strong, rmac), (alt_strong, alt_rmac) = word[:pairs]
          token = { "form" => Normalize.nfc(form), "unaccented" => Normalize.nfc(word[:form]),
                    "strong" => "G#{strong}", "rmac" => rmac }
          token.merge!("alt_strong" => "G#{alt_strong}", "alt_rmac" => alt_rmac) if alt_strong
          token
        end
      end

      private

      def rows(path)
        table = CSV.parse(SourceRead.utf8_file(path, label: "rp-byzantine"))
        header = table.shift
        raise ParseError, "#{path}: header #{header.inspect} is not #{HEADER.join(',')}" unless header == HEADER

        table.each_with_index.map do |(chapter, verse, text), index|
          unless chapter.to_s.match?(NUMBER) && verse.to_s.match?(NUMBER)
            raise ParseError, "#{path}:#{index + 2}: not a chapter,verse,text row"
          end

          [Integer(chapter, 10), Integer(verse, 10), text.to_s]
        end
      rescue CSV::MalformedCSVError, ArgumentError => e
        raise ParseError, "#{path}: #{e.message}"
      end

      def words(text, label:)
        words = []
        text.split.each { |piece| read_piece(piece, words, label) }
        bad = words.find { |w| w[:pairs].empty? || w[:pairs].any? { |_, rmac| rmac.nil? } }
        raise ParseError, "#{label}: word #{bad[:form]} lacks a number/parsing pair" if bad

        words
      end

      # One whitespace piece of a tagged verse: a Strong's number opens a
      # pair on the last word, a braced parsing closes it, anything else is
      # the next word.
      def read_piece(piece, words, label)
        if piece.match?(NUMBER)
          raise ParseError, "#{label}: a Strong's number before any word" if words.empty?

          words.last[:pairs] << [piece, nil]
        elsif (tag = TAG.match(piece))
          pair = words.last&.dig(:pairs)&.last
          raise ParseError, "#{label}: parsing #{piece} without a number" if pair.nil? || pair[1]

          pair[1] = tag[1]
        else
          words << { form: piece, pairs: [] }
        end
      end
    end
  end
end
