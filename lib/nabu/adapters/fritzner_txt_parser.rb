# frozen_string_literal: true

require_relative "definitions_json_parser"

module Nabu
  module Adapters
    # The Fritzner shape of the definitions-json family: the plain-text
    # origin file of stscoundrel's Old Norwegian dictionary builder, one
    # entry per line as "headword|word class|definition" (fritzner
    # adapter). The npm package, the JSON/DSL/XML exports and the SQLite
    # aggregate's JSON are all generated from this file. Streamed line by
    # line (SourceRead.utf8_lines; 14 MB, lines up to ~70 KB); the
    # definitions-json numbering of homographs is inherited (a headword
    # printed more than once numbers every occurrence, "æ:1", "æ:2").
    #
    # - The definition is the third field AND everything after it: 4 lines
    #   carry a literal "|" inside the text (a quoted German verse, a
    #   saga citation), which the builder's own reader cuts off — kept
    #   verbatim here.
    # - body: the definition, NFC, whitespace runs collapsed; otherwise
    #   verbatim (it repeats the headword and word class as the book
    #   prints them: "heimr, m. (G. -s, N. Pl. -ar) 1) Sted …").
    # - annotations: {"pos" => <word class verbatim>} ("m", "f", "adj",
    #   "n pl", "v r", "Interjection" …, 71 distinct values) — except the
    #   builder's placeholder "uten ordklasse" ("without word class", 386
    #   lines), which is no word class and mints no annotation.
    # - gloss: nil — the Dano-Norwegian glosses sit in running text with
    #   no field or markup marking them (declared unmined).
    # - A line without the three fields (1 in the file: the stray page
    #   header "Side") mints no entry — skipped by rule, counted in
    #   #skipped.
    # - Headwords keep the book's "?" of uncertain words ("kafl?").
    class FritznerTxtParser < DefinitionsJsonParser
      NO_WORD_CLASS = "uten ordklasse"
      private_constant :NO_WORD_CLASS

      # Lines skipped by rule (fewer than three fields) in the last #entries.
      attr_reader :skipped

      def initialize(language:)
        super
        @skipped = 0
      end

      private

      def load(path)
        @skipped = 0
        SourceRead.utf8_lines(path, label: "fritzner-txt").filter_map do |line|
          fields = line.chomp.split("|", 3)
          next fields if fields.size == 3

          @skipped += 1 unless line.strip.empty?
          nil
        end
      end

      def word(fields, path)
        w = fields[0].strip
        raise Nabu::ParseError, "fritzner-txt: #{path}: line without a headword" if w.empty?

        Nabu::Normalize.nfc(w)
      end

      def build(fields, word, entry_id)
        word_class = fields[1].strip
        annotations = word_class.empty? || word_class == NO_WORD_CLASS ? {} : { "pos" => Nabu::Normalize.nfc(word_class) }
        Nabu::DictionaryEntry.new(
          entry_id: entry_id, key_raw: word, language: @language,
          headword: word,
          headword_folded: Nabu::Normalize.search_form(word, language: @language),
          body: Nabu::Normalize.nfc(fields[2]).gsub(/\s+/, " ").strip,
          annotations: annotations
        )
      end
    end
  end
end
