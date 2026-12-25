# frozen_string_literal: true

require "json"

require_relative "../errors"
require_relative "source_read"

module Nabu
  module Adapters
    # The read seam over Oliver Hellwig's automatic lemmatization of GRETIL
    # texts (github.com/OliverHellwig/sanskrit, corpus/GRETIL/, fetched by
    # Adapters::GretilLemmas into canonical/gretil-lemmas/). Read-only; the
    # module mints no documents.
    #
    # == What upstream serves (the delivery grains)
    #
    # - corpus/GRETIL/<stem>.txt — Hellwig's reformatted plain text of one
    #   GRETIL work (254 files): a "#Tag:value" header, "||"-led meta lines
    #   (page breaks, mūla quotations, speakers), and one Sanskrit line per
    #   text line, verse ids kept inline ("… // Ang_1.1"). READ for the
    #   join only — the library's text of these works is the held gretil
    #   TEI; this text is never loaded as passages.
    # - corpus/GRETIL/corpus/<stem>.json — the lemmatization (254 files):
    #   {text, author, dataEntry, edition, lines: [[{w: lemma, v: in DCS
    #   vocabulary?}, …], …]}, one lemma list per text line, in token order,
    #   with NO surface forms. ACCEPTED: the silver layer.
    # - corpus/readme.md, corpus/GRETIL/readme.md — provenance prose.
    #
    # == Pairing a text line with its lemma line (asserted, never forced)
    #
    # Upstream's lemma lines answer the text's content lines (neither "#"
    # nor "||"-led, carrying a letter) one for one in 219 of the 254 files;
    # in the other 35 a few lines have no lemma line (a trailing colophon, a
    # dropped heading) or the reverse. A pair's score is the share of its
    # lemmas (two letters or more, diacritics and case folded) whose first
    # two letters occur in the line in order — about 0.8 for a true pair,
    # 0.3 for a neighbour's lemmas. The two lists are ALIGNED as a whole
    # (dynamic programming within BAND lines of the count difference): a
    # pair gains its score less MIN_SCORE, a line left unpaired on either
    # side costs GAP, and the best total wins — so a shift is placed where
    # the evidence of the whole text puts it, not where a walk first
    # stumbles. Lines left unpaired are counted. A pair stands confirmed
    # when the mean score of it and its WINDOW neighbours on each side
    # reaches MIN_SCORE; an unconfirmed pair lands no rows.
    class GretilLemmaLayer
      TEXT_DIR = File.join("corpus", "GRETIL")
      LEMMA_DIR = File.join(TEXT_DIR, "corpus")
      WINDOW = 2
      MIN_SCORE = 0.5
      GAP = 0.5
      BAND = 8

      # A verse or line id inline in a text line ("Ang_1.1", "1.001ab",
      # "AP_1.001ab") or a footnote number — dropped from both sides of
      # every text comparison.
      CITATION = /(?:[A-Za-z]+_)?\d[\d.,]*[a-z]{0,4}/

      # A file the seam cannot read faithfully.
      class FormatError < Nabu::Error; end

      # One paired line: the text line, its lemmas (upstream order), and
      # whether the pairing is confirmed.
      Unit = Data.define(:text, :lemmas, :confirmed)

      # One work: its units in text order and what the pairing left over.
      Work = Data.define(:stem, :title, :units, :unpaired_text, :unpaired_lemmas)

      # The comparison fold for locating a line in held text: citations
      # dropped, NFC, lowercased, letters and marks only (spaces, daṇḍas,
      # apostrophes and avagrahas gone — upstream reformatted them).
      def self.locate_fold(text)
        text.unicode_normalize(:nfc).gsub(CITATION, " ").downcase.scan(/[\p{L}\p{M}]+/).join
      end

      # The letters-only fold the pairing score reads (diacritics dropped).
      def self.bare(text)
        text.unicode_normalize(:nfd).gsub(/\p{M}/, "").downcase.gsub(/[^a-z]/, "")
      end

      # The share of +lemmas+ (two letters or more) whose first two letters
      # occur in +text+ in order; nil when no lemma qualifies.
      def self.score(text, lemmas)
        read(bare(text.gsub(CITATION, " ")), heads(lemmas))
      end

      # The two-letter heads of +lemmas+ the score reads (shorter ones skipped).
      def self.heads(lemmas)
        lemmas.filter_map { |lemma| bare(lemma)[0, 2] }.select { |head| head.size == 2 }
      end

      # The score of pre-folded +line+ against pre-folded +heads+.
      def self.read(line, heads)
        return nil if heads.empty?

        position = 0
        hits = 0
        heads.each do |head|
          found = line.index(head, position) or next
          hits += 1
          position = found + 1
        end
        hits.fdiv(heads.size)
      end

      def initialize(dir)
        @dir = dir
      end

      attr_reader :dir

      # The work stems carrying both a text and a lemma file, sorted.
      def stems
        lemma = Dir.glob("*.json", base: File.join(@dir, LEMMA_DIR)).map { |name| File.basename(name, ".json") }
        lemma.select { |stem| File.file?(text_path(stem)) }.sort
      end

      # Every lemma file stem, sorted (a stem without its text is counted by
      # the caller as unpairable).
      def lemma_stems
        Dir.glob("*.json", base: File.join(@dir, LEMMA_DIR)).map { |name| File.basename(name, ".json") }.sort
      end

      def work(stem)
        data = read_json(File.join(@dir, LEMMA_DIR, "#{stem}.json"))
        lines = Array(data["lines"]).map { |line| Array(line).filter_map { |token| token["w"]&.to_s } }
        texts = content_lines(stem)
        units, unpaired_text, unpaired_lemmas = pair(texts, lines)
        Work.new(stem: stem, title: data["text"].to_s, units: units, unpaired_text: unpaired_text,
                 unpaired_lemmas: unpaired_lemmas)
      end

      # The class note's pairing over caller-read lines: +texts+ (content
      # line strings) against +lines+ (one lemma list per line) → the pairs
      # in text order, [[text index, lemma index, confirmed?], …]. The Vedic
      # Prose Corpus (Adapters::VedicProseCorpus) pairs its own files
      # through it.
      def pair_lines(texts, lines)
        bare = texts.map { |text| self.class.bare(text.gsub(CITATION, " ")) }
        heads = lines.map { |lemmas| self.class.heads(lemmas) }
        score = ->(i, j) { self.class.read(bare[i], heads[j]) || MIN_SCORE }
        matches = align(texts.size, lines.size, score)
        scores = matches.map { |i, j| score.call(i, j) }
        matches.each_with_index.map do |(i, j), k|
          near = scores[[k - WINDOW, 0].max..(k + WINDOW)]
          [i, j, near.sum / near.size >= MIN_SCORE]
        end
      end

      private

      def text_path(stem) = File.join(@dir, TEXT_DIR, "#{stem}.txt")

      # The text's content lines: not "#"/"||"-led, carrying a letter.
      def content_lines(stem)
        SourceRead.utf8_file(text_path(stem), label: "gretil-lemmas").each_line(chomp: true).reject do |line|
          head = line.lstrip
          head.start_with?("#", "||") || !head.match?(/\p{L}/)
        end
      rescue Errno::ENOENT, Nabu::ParseError => e
        raise FormatError, "#{stem}: #{e.message}"
      end

      # [units, unpaired text lines, unpaired lemma lines] — the class note.
      def pair(texts, lines)
        units = pair_lines(texts, lines).map do |i, j, confirmed|
          Unit.new(text: texts[i], lemmas: lines[j], confirmed: confirmed)
        end
        [units, texts.size - units.size, lines.size - units.size]
      end

      # The best [[text index, lemma index], …] alignment. Cells are (i, d):
      # i text lines and i + d lemma lines consumed; d stays within BAND of
      # the band the count difference spans.
      def align(text_count, line_count, score)
        return [] if text_count.zero? || line_count.zero?

        low = [0, line_count - text_count].min - BAND
        high = [0, line_count - text_count].max + BAND
        width = high - low + 1
        best = Array.new((text_count + 1) * width, -Float::INFINITY)
        back = Array.new((text_count + 1) * width)
        best[-low] = 0.0
        relax = lambda do |cell, value, from|
          return unless value > best[cell]

          best[cell] = value
          back[cell] = from
        end
        (0..text_count).each do |i|
          (low..high).each do |d|
            cell = (i * width) + d - low
            value = best[cell]
            j = i + d
            next if value == -Float::INFINITY || j.negative? || j > line_count

            relax.call(cell + 1, value - GAP, cell) if j < line_count && d < high
            relax.call(cell + width - 1, value - GAP, cell) if i < text_count && d > low
            next unless i < text_count && j < line_count

            relax.call(cell + width, value + score.call(i, j) - MIN_SCORE, cell)
          end
        end
        trace(back, (text_count * width) + line_count - text_count - low, width, low)
      end

      # Walk the back-pointers from the end cell; a step that moves both i
      # and the lemma count by one is a pair.
      def trace(back, cell, width, low)
        pairs = []
        while (from = back[cell])
          i = cell / width
          pairs << [i - 1, i - 1 + ((from % width) + low)] if cell - from == width
          cell = from
        end
        pairs.reverse
      end

      def read_json(path)
        JSON.parse(SourceRead.utf8_file(path, label: "gretil-lemmas"))
      rescue JSON::ParserError, Errno::ENOENT, Nabu::ParseError => e
        raise FormatError, "#{path}: #{e.message}"
      end
    end
  end
end
