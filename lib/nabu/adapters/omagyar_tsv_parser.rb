# frozen_string_literal: true

module Nabu
  module Adapters
    # The `omagyar-tsv` parser family: the Old Hungarian Corpus's per-text
    # "tsv file containing every text processing level" (served as
    # documents/<lib>/<text>/rmkinput). Shape, from the corpus's Texts page
    # and the files themselves (censused 2026-12-23):
    #
    #   line 1     "@locus = <n> <name> … <name>" — n locus columns and
    #              their (Hungarian) names: "1 sor" (line), "2 versszak sor"
    #              (stanza, line), "3 oldal könyv_fejezet vers" (page,
    #              book_chapter, verse), "3 sorszám keletkezés cím" (letter
    #              number, origin, title)
    #   rows       n locus values, then the word in its original
    #              orthography, its normalized form, an interpretation, a
    #              detached verbal prefix, a remark ("TITLE" on rubric
    #              words), the lemma and the morphological analysis —
    #              trailing empty columns may be cut
    #   blank line a sentence boundary
    #
    # Punctuation the editors supplied has an empty original column and the
    # mark in the normalized one; a row with both forms empty is noise
    # (stray locus-only rows in the Bible files) and yields nothing. Values
    # are yielded VERBATIM — NFC is the adapter boundary's job. Malformed
    # UTF-8 or a missing @locus line raises Nabu::ParseError.
    class OmagyarTsvParser
      Token = Data.define(:loci, :orig, :norm, :interp, :prefix, :remark, :lemma, :morph)
      Result = Data.define(:locus_names, :sentences)

      HEADER = /\A@locus = (?<count>\d+)(?<names>.*)\z/
      FIELDS = %i[orig norm interp prefix remark lemma morph].freeze

      def parse(path)
        locus_names = nil
        sentences = []
        current = []
        File.foreach(path, encoding: Encoding::UTF_8).with_index(1) do |line, number|
          line = line.chomp
          unless line.valid_encoding?
            raise Nabu::ParseError,
                  "omagyar-tsv: malformed UTF-8 at line #{number} of #{path}"
          end

          if locus_names.nil?
            locus_names = header!(line, path)
            next
          end
          if line.strip.empty?
            sentences << current unless current.empty?
            current = []
            next
          end
          token = token(line, locus_names.size)
          current << token if token
        end
        raise Nabu::ParseError, "omagyar-tsv: empty file #{path}" if locus_names.nil?

        sentences << current unless current.empty?
        Result.new(locus_names: locus_names, sentences: sentences)
      end

      private

      def header!(line, path)
        match = HEADER.match(line.delete_suffix("\t").strip)
        raise Nabu::ParseError, "omagyar-tsv: no @locus header in #{path}" unless match

        names = match[:names].split(/[\t ]+/).reject(&:empty?)
        count = Integer(match[:count], 10)
        if names.size != count
          raise Nabu::ParseError,
                "omagyar-tsv: @locus names #{names.inspect} ≠ #{count} in #{path}"
        end

        names
      end

      def token(line, locus_count)
        cells = line.split("\t", -1)
        loci = cells.first(locus_count)
        values = FIELDS.each_with_index.to_h { |field, index| [field, cells[locus_count + index].to_s] }
        return nil if values[:orig].strip.empty? && values[:norm].strip.empty?

        Token.new(loci: loci, **values)
      end
    end
  end
end
