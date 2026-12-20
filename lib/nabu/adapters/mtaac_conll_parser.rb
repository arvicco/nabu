# frozen_string_literal: true

require_relative "../atf_tokenizer"
require_relative "../normalize"
require_relative "source_read"

module Nabu
  module Adapters
    # The MTAAC morphology CoNLL family (first consumer: mtaac). One file
    # per text, named by its CDLI P-number, in the column set the files
    # declare themselves:
    #
    #   #new_text=P100065
    #   # ID	FORM	SEGM	XPOSTAG	HEAD	DEPREL	MISC
    #   o.1.3	ku3-babbar	kugbabbar[silver]	N	_	_	_
    #
    # ID is "<surface>.<line>.<word>" (o.1.3; r.1'.2 for a primed line;
    # ".col1.1.1" where the surface is left empty); FORM is the CDLI C-ATF
    # transliteration of the word; SEGM its morphological segmentation, the
    # lexical base followed by its English guide word in brackets and the
    # morphemes hyphen-joined, the morphemes the scribe did not write
    # bracketed with a leading hyphen ("i[-b]-ag[measure]-e-a"); XPOSTAG the
    # MTAAC tag, the word class and its morphology in one dotted string
    # ("PN.GEN.TERM", "FIN.3-SG-H-A.V.3-SG-P"). HEAD and DEPREL are empty
    # in this corpus (no syntax yet); MISC is "E" on the ETCSRI-derived
    # files. No house decoder for the MTAAC tagset exists: SEGM and XPOSTAG
    # ride every token verbatim ("segm", "xpos"), never re-interpreted.
    #
    # == One passage per line
    #
    # Words group into passages by the ID less its word number, in file
    # order — the tablet line, the grain the held Oracc and CDLI editions of
    # the same tablets cite (o.1, r.8). The passage text is the line's
    # forms joined by spaces, in Unicode ATF: the C-ATF ASCII conventions
    # (sz → š, s, → ṣ, t, → ṭ, index digits → subscripts) folded by
    # AtfTokenizer's own C-ATF fold, the convention of the held Oracc
    # editions, so an MTAAC line and the Oracc line of the same tablet
    # read — and fold — alike. The upstream spelling rides each token
    # verbatim ("atf").
    #
    # == The lemma: two conventions
    #
    # The lexical base is the segment carrying a bracketed guide word that
    # is not a morpheme slot (not "[-…]"). The two upstream halves write it
    # differently, so the caller names the convention:
    # - :manual (morph/to_dict, annotated by hand): a normalized citation
    #   form, the base is the LAST hyphen-joined segment before the
    #   bracket — "b-i-n-dug[speak][-ø]" → dug, "Minesz[1]-ta" → Minesz.
    # - :etcsri (morph/external, projected from ETCSRI): the base is the
    #   whole transliterated stem before the bracket, hyphens and all —
    #   "da-da[3]" → da-da, "{d}nanna-gal-zu[1]" → {d}nanna-gal-zu.
    # The base is folded like the form (Minesz → Mineš, the Oracc
    # citation form). A guide word "_" marks a broken word and "unknown"
    # an unidentified one: neither mints a lemma (the token keeps its form
    # and tags). A token with two lexical bases (the fraction
    # "igi4(disz)[one]gal[fraction]", 20 tokens) takes the first.
    class MtaacConllParser
      COLUMNS = %w[id form segm xpos head deprel misc].freeze
      NEW_TEXT = /\A#\s*new_text=(\S+)/
      # A bracketed guide word after a base: the base run (no brackets) and
      # the gloss, which never opens with a morpheme-slot hyphen.
      LEXICAL_MANUAL = /([^\[\]-]*)\[([^\]-][^\]]*)\]/
      LEXICAL_ETCSRI = /(?:\A|\])([^\[\]]*)\[([^\]-][^\]]*)\]/
      NO_LEMMA = %w[_ unknown].freeze
      CONVENTIONS = %i[manual etcsri].freeze

      Line = Data.define(:id, :tokens)
      Text = Data.define(:id, :source_note, :lines)

      def initialize
        @fold = AtfTokenizer.new(dialect: :catf)
      end

      # One file → a Text: its declared id, the "#source:" note (the
      # ETCSRI files name their Q-number there) and its lines in order.
      def parse_file(path, convention:)
        raise ArgumentError, "unknown convention #{convention.inspect}" unless CONVENTIONS.include?(convention)

        id = nil
        note = nil
        lines = {}
        SourceRead.utf8_lines(path, label: "mtaac conll") do |raw|
          line = raw.delete("\r").chomp
          stripped = line.strip
          next if stripped.empty?

          if stripped.start_with?("#")
            id ||= stripped[NEW_TEXT, 1]
            note ||= stripped.delete_prefix("#source:").strip if stripped.start_with?("#source:")
            next
          end
          cells = line.split("\t", -1)
          next if cells.size < 2

          word_id = cells[0].strip
          next if word_id.empty? || word_id == "_" # an all-"_" row (P100723): no word at all

          line_id = word_id.include?(".") ? word_id.sub(/\.[^.]*\z/, "") : word_id
          (lines[line_id] ||= []) << token(cells, convention)
        end
        Text.new(id: id, source_note: note,
                 lines: lines.map { |line_id, tokens| Line.new(id: line_id, tokens: tokens) })
      end

      # A line's text: the tokens' folded forms, space-joined, NFC.
      def self.text(tokens)
        Normalize.nfc(tokens.filter_map { |token| token["form"] }.join(" "))
      end

      # The lexical base and guide word of a SEGM cell, or nil.
      def self.lexical(segm, convention:)
        pattern = convention == :manual ? LEXICAL_MANUAL : LEXICAL_ETCSRI
        segm.to_s.scan(pattern).each do |base, gloss|
          base = base.delete_prefix("-").strip
          return [base, gloss] unless base.empty?
        end
        nil
      end

      private

      def token(cells, convention)
        values = COLUMNS.each_with_index.to_h { |name, index| [name, present(cells[index])] }
        atf = values["form"]
        token = { "form" => (Normalize.nfc(@fold.fold(atf)) if atf), "atf" => atf }
        base, gloss = self.class.lexical(values["segm"], convention: convention)
        unless base.nil? || NO_LEMMA.include?(gloss)
          token["lemma"] = Normalize.nfc(@fold.fold(base))
          token["gw"] = gloss
        end
        token["segm"] = values["segm"]
        token["xpos"] = values["xpos"]
        token.compact
      end

      def present(cell)
        value = cell.to_s.strip
        value.empty? || value == "_" ? nil : value
      end
    end
  end
end
