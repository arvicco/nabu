# frozen_string_literal: true

require_relative "digiliblt_conllu_parser"

module Nabu
  module Adapters
    # Streaming parser for CIRCSE's LiLa-linked CoNLL-U of a FRAGMENT corpus
    # (github.com/CIRCSE/QuintusEnniusOperaOmnia) — a member of the
    # `digiliblt-conllu` family: the same `# key=value` document header, the
    # same ten CoNLL-U columns plus the LiLa lemma-bank IRI column, read by
    # the same streaming state machine (DigilibltConlluParser).
    #
    # == Where the dialect differs (censused over all six Ennius files,
    # 2026-12-13)
    #
    #   1. No `# sent_id` and no `# text` on any of the 886 sentence blocks:
    #      the only address is MISC CitationHierarchy=<work>, Fr. NNN, V. NN
    #      ("Liber 1, Fr. 032, V. 01", "Cothurnatae, Achilles, Fr. 443, V. 01";
    #      the Satura's bare "Fr. 700, V. 01"), on every token.
    #   2. A fragment holds one or more sentence blocks (the Annales dream of
    #      Ilia, Fr. 032, is five sentences over seventeen verses); no block
    #      spans two fragments, and a fragment's blocks are consecutive.
    #   3. Unlinked tokens carry `_` in the LiLa column (punctuation, the
    #      multiword ranges), never an empty cell; docAuthor is a LiLa author
    #      IRI, not a name.
    #   4. Multiword tokens (lacrimansque = lacrimans + que) are UD ranges;
    #      SpaceAfter=No sits on the members, not on the range line.
    #
    # == Passage minting
    #
    # One passage per FRAGMENT — the unit a fragment corpus is cited by:
    # - urn = "<document-urn>:<fragment number as upstream writes it>"
    #   ("…:032"); sequence = fragment order from 0.
    # - text = the fragment's sentences, each reconstructed from FORM (a
    #   range's own form, its members skipped; SpaceAfter=No glues), joined
    #   by a space; NFC. The edition's brackets (<facit iniuriam>,
    #   P[h]ilosop[h]ari) stay verbatim.
    # - annotations: "tokens" (every block's, in order, each with its "verse"),
    #   "citation" ("Liber 1, Fr. 032" — work and fragment), "work" (absent
    #   when the citation names none), "fragment", "verses" ("01–17", or the
    #   one verse), "sentences" (upstream's sentence-block count).
    # A block without a fragment citation, or one spanning two fragments, is
    # damage: ParseError naming the file and line.
    class LilaFragmentsConlluParser < DigilibltConlluParser
      FRAGMENT = /\A(?:(?<work>.+?), )?Fr\. (?<fragment>[^,]+), V\. (?<verse>.+)\z/
      MULTIWORD = /\A\d+-(\d+)\z/
      private_constant :FRAGMENT, :MULTIWORD

      def parse(source, urn:, language:, title: nil, metadata: {}, license_override: nil,
                canonical_path: nil)
        path = canonical_path || (source.is_a?(String) ? source : source.path)
        header, blocks = split_stream(source, path: path)
        document = Nabu::Document.new(
          urn: urn, language: language,
          title: title || presence(header["docTitle"]),
          metadata: header_metadata(header).merge(metadata),
          canonical_path: path, license_override: license_override
        )
        fragments(blocks, path).each_with_index do |(number, members), sequence|
          document << fragment_passage(number, members, document_urn: urn, language: language, sequence: sequence)
        end
        raise Nabu::ParseError, "#{path}: no sentence blocks found" if document.empty?

        document
      rescue Nabu::ValidationError => e
        raise Nabu::ParseError, "#{path}: #{e.message}"
      end

      private

      def header_metadata(header)
        {
          "doc_id" => presence(header["docId"]),
          "work" => presence(header["docTitle"]),
          "author_uri" => presence(header["docAuthor"]),
          "contributor" => presence(header["contributor"]),
          "corpus_ref" => presence(header["corpusRef"]),
          "source_description" => presence(header["description"])
        }.compact
      end

      # [[fragment number, [[block, citation parts per token], …]], …] in
      # file order — consecutive blocks of one fragment grouped.
      def fragments(blocks, path)
        blocks.each_with_object([]) do |block, groups|
          cited = block.tokens.map { |columns| [columns, citation_parts(columns)] }
          numbers = cited.map { |_, parts| parts && parts[:fragment] }.uniq
          if numbers.include?(nil)
            raise Nabu::ParseError, "#{path}:#{block.first_line}: token without a fragment citation " \
                                    "(no fragment citation in MISC CitationHierarchy)"
          end
          if numbers.size > 1
            raise Nabu::ParseError, "#{path}:#{block.first_line}: sentence block spans fragments " \
                                    "#{numbers.join(' and ')}"
          end

          if groups.last && groups.last.first == numbers.first
            groups.last.last << cited
          else
            groups << [numbers.first, [cited]]
          end
        end
      end

      def citation_parts(columns)
        value = columns[STANDARD_COLUMNS - 1].to_s[CITATION, 1]
        match = value && FRAGMENT.match(value.strip)
        match && { work: match[:work], fragment: match[:fragment], verse: match[:verse] }
      end

      def fragment_passage(number, members, document_urn:, language:, sequence:)
        first = members.first.first.last
        verses = members.flat_map { |cited| cited.map { |_, parts| parts[:verse] } }.uniq
        annotations = {
          "tokens" => members.flat_map { |cited| cited.map { |columns, parts| token(columns, parts) } },
          "citation" => [first[:work], "Fr. #{number}"].compact.join(", "),
          "work" => first[:work],
          "fragment" => number,
          "verses" => verses.size == 1 ? verses.first : "#{verses.first}–#{verses.last}",
          "sentences" => members.size
        }.compact
        Nabu::Passage.new(
          urn: "#{document_urn}:#{number}", language: language, sequence: sequence,
          text: Nabu::Normalize.nfc(members.map { |cited| surface(cited.map(&:first)) }.join(" ")),
          annotations: annotations
        )
      end

      # The inherited token keys, the LiLa IRI only when linked (`_` is
      # upstream's unlinked mark here), and the verse.
      def token(columns, parts)
        hash = token_hash(columns)
        hash.delete("lila") if hash["lila"]&.all?("_")
        hash.merge("verse" => parts[:verse])
      end

      # One sentence block's surface from FORM: a multiword range prints its
      # own form and its members are skipped; SpaceAfter=No (on the range
      # line or its last member) glues to the next form.
      def surface(rows)
        pieces = []
        covered = nil
        rows.each_with_index do |columns, index|
          id = columns[0]
          if (range = MULTIWORD.match(id))
            covered = range[1]
            last = rows[(index + 1)..].find { |member| member[0] == covered }
            pieces << [columns[1], glued?(columns) || (last && glued?(last))]
          elsif covered && id.to_i <= covered.to_i
            next
          else
            pieces << [columns[1], glued?(columns)]
          end
        end
        last = pieces.size - 1
        pieces.each_with_index.map { |(form, glued), index| glued || index == last ? form : "#{form} " }.join
      end

      def glued?(columns)
        columns[STANDARD_COLUMNS - 1].to_s.split("|").include?("SpaceAfter=No")
      end
    end
  end
end
