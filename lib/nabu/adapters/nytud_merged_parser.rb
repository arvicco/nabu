# frozen_string_literal: true

module Nabu
  module Adapters
    # The `nytud-merged` parser family: the sentence-aligned "merged" text
    # files of the old-text databases of the Research Institute for
    # Linguistics, Budapest (corpus.nytud.hu, …/aligned/sentence/
    # <name>_merged.txt). One block per sentence, blocks parted by a blank
    # line; every line of a block opens with the sentence's number and a
    # space, and the block carries one line per layer in an order fixed for
    # the whole collection but stated nowhere in the file:
    #
    #   1 kɯʃno murtlen ɕəlɯkez.          ← IPA
    #   1 ki̊šno-murtlän śɵli̊kez.          ← Munkácsi's transcription
    #   1 кышно муртлэн сьӧлыкез.          ← Cyrillic
    #   1 the women's sin.                 ← English
    #   1 Az asszonynak bűne.              ← Hungarian
    #
    # So the caller names the layers (+layers:+, in file order) and the
    # family holds the file to them: a block with another line count, a
    # block whose lines agree on no number, or a number met twice raises
    # Nabu::ParseError naming the file and the sentence. The number is
    # upstream's own token (0-based in some collections, 1-based in others;
    # the Steinitz files print a few English lines as "41." — the full
    # stop is dropped). Text is yielded verbatim; NFC is the adapter
    # boundary's job.
    class NytudMergedParser
      # +misnumbered+: layer => the other number a minority line printed.
      Sentence = Data.define(:number, :layers, :misnumbered)

      BOM = [0xFEFF].pack("U").freeze # a byte-order mark some editors prepend
      NUMBERED_LINE = /\A(?<number>\d+)\.?(?:[ \t]+(?<text>.*))?\z/

      def initialize(layers:)
        @layers = layers.dup.freeze
      end

      # +path+ → [Sentence], in file order.
      def sentences(path)
        content = File.read(path, encoding: Encoding::UTF_8)
        raise Nabu::ParseError, "nytud-merged: malformed UTF-8 in #{path}" unless content.valid_encoding?

        seen = {}
        blocks(content).map do |lines|
          sentence = sentence(lines, path)
          raise Nabu::ParseError, "nytud-merged: sentence #{sentence.number} repeated in #{path}" if
            seen[sentence.number]

          seen[sentence.number] = true
          sentence
        end
      end

      private

      def blocks(content)
        lines = content.delete_prefix(BOM).split(/\r?\n/)
        chunks = lines.chunk_while { |_a, b| !b.strip.empty? }
        chunks.map { |chunk| chunk.reject { |line| line.strip.empty? } }.reject(&:empty?)
      end

      def sentence(lines, path)
        numbered = lines.map do |line|
          match = line.match(NUMBERED_LINE)
          raise Nabu::ParseError, "nytud-merged: unnumbered line #{line[0, 60].inspect} in #{path}" unless match

          [match[:number], match[:text].to_s.strip]
        end
        number = block_number(numbered, path)
        unless numbered.size == @layers.size
          raise Nabu::ParseError, "nytud-merged: sentence #{number} has #{numbered.size} " \
                                  "line#{'s' unless numbered.size == 1} for #{@layers.size} layers in #{path}"
        end

        texts = numbered.map { |(_, text)| text.empty? ? nil : text }
        misnumbered = @layers.zip(numbered.map(&:first)).reject { |(_, n)| n == number }.to_h
        Sentence.new(number: number, layers: @layers.zip(texts).to_h, misnumbered: misnumbered)
      end

      # The number most of the block's lines print. The block, not the
      # number, places a line (Steinitz's text 1 prints "152" on the English
      # line of sentence 151): a minority of misprinted lines is kept and
      # reported in Sentence#misnumbered; a block with no majority raises.
      def block_number(numbered, path)
        tally = numbered.map(&:first).tally
        number, count = tally.max_by { |(_, n)| n }
        return number if count * 2 > numbered.size

        raise Nabu::ParseError, "nytud-merged: a block mixes numbers #{tally.keys.join(', ')} with no " \
                                "majority in #{path}"
      end
    end
  end
end
