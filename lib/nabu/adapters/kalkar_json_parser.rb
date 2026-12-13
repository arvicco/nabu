# frozen_string_literal: true

require "zlib"
require_relative "definitions_json_parser"

module Nabu
  module Adapters
    # The Kalkar shape of the definitions-json family: a gzipped top-level
    # JSON array of {"headword": String, "definitions": [String, ...]}
    # records — the OCR'd columns of Otto Kalkar's Ordbog til det ældre
    # danske Sprog as stscoundrel's builder splits them (kalkar adapter).
    # The definitions-json numbering of homographs is inherited (a headword
    # printed more than once numbers every occurrence, "Abe:1", "Abe:2").
    #
    # Unlike the Cleasby-Vigfusson/Zoëga files there is no markup: the
    # strings are plain OCR text, so the body keeps them VERBATIM — no tag
    # stripping and no entity decoding (the OCR leaves stray "<" and ">"
    # that a tag-stripper would eat whole spans between), only NFC and
    # whitespace runs collapsed. One body line per definition string.
    #
    # - gloss: nil — the book glosses in Danish inside running text, with
    #   no field or markup marking the gloss (declared unmined).
    # - A record whose definitions carry no text at all (41 in the
    #   2024-06-02 build: OCR column debris such as "Aasen", "Hem2299")
    #   mints no entry — skipped by rule and counted in #skipped.
    # - OCR damage in headwords ("Venderne.", "Bomer;") stays verbatim:
    #   canonical means canonical; corrections are enrichments.
    class KalkarJsonParser < DefinitionsJsonParser
      # Records skipped by rule (no definition text) in the last #entries.
      attr_reader :skipped

      def initialize(language:)
        super
        @skipped = 0
      end

      private

      def load(path)
        data = JSON.parse(SourceRead.utf8_gzip(path, label: "kalkar-json"))
        unless data.is_a?(Array) && data.all?(Hash)
          raise Nabu::ParseError, "kalkar-json: #{path}: top level is not an array of records"
        end

        kept = data.reject { |record| definitions(record).empty? }
        @skipped = data.size - kept.size
        kept
      rescue JSON::ParserError => e
        raise Nabu::ParseError, "kalkar-json: malformed JSON in #{path}: #{e.message}"
      rescue Zlib::Error => e
        raise Nabu::ParseError, "kalkar-json: unreadable gzip #{path}: #{e.message}"
      end

      def word(record, path)
        w = record["headword"]
        unless w.is_a?(String) && !w.strip.empty?
          raise Nabu::ParseError, "kalkar-json: #{path}: record without a headword"
        end

        Nabu::Normalize.nfc(w.strip)
      end

      def build(record, word, entry_id)
        Nabu::DictionaryEntry.new(
          entry_id: entry_id, key_raw: word, language: @language,
          headword: word,
          headword_folded: Nabu::Normalize.search_form(word, language: @language),
          body: definitions(record).join("\n")
        )
      end

      # The record's definition strings as body lines: NFC, whitespace runs
      # collapsed, empty strings dropped. Verbatim otherwise.
      def definitions(record)
        Array(record["definitions"]).map { |d| Nabu::Normalize.nfc(d.to_s).gsub(/\s+/, " ").strip }
                                    .reject(&:empty?)
      end
    end
  end
end
