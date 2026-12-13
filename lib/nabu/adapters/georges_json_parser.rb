# frozen_string_literal: true

require "json"
require "cgi"
require_relative "../normalize"
require_relative "../json_array_splitter"
require_relative "source_read"

module Nabu
  module Adapters
    # The georges-json parser family: one part file of the Poliorcetes
    # JSON edition of Georges, Ausführliches lateinisch-deutsches
    # Handwörterbuch — a single-line envelope object
    #
    #   {"teil": 1, "teile": 4, "eintraege": [{...}, ...]}
    #
    # whose LAST member is the entry array. Each element carries "id"
    # ("georges_054289"), "lemma" (the homograph-numbered key, "A [1]"),
    # "lemma_sauber" (the clean headword), "sortierschluessel" (the sort
    # key), "kurzdefinition" (the first ~200 characters of the plain text —
    # a preview, never stored), "volltext" (the article as plain text) and
    # "html" (the article in Zeno.org's markup: <p> paragraphs, <b> forms,
    # <i> the German glosses and labels).
    #
    # Streaming: a part file is ~16 MB on ONE line, so it is never parsed
    # whole. The envelope head (everything before the array's "[") is
    # parsed on its own and checked; Nabu::JsonArraySplitter then walks
    # the embedded array from that offset (trailer: the envelope's closing
    # "}"), and each element is read back by offset and parsed alone.
    #
    # Per element, one DictionaryEntry:
    #
    # - entry_id: upstream's "id" verbatim — a stable key assigned by the
    #   edition, unique across the four parts.
    # - key_raw: "lemma" verbatim (keeps the " [n]" homograph number).
    # - headword: "lemma_sauber", NFC; headword_folded its lat search form.
    # - body: the html, one line per <p> paragraph, markup stripped, HTML
    #   entities decoded, whitespace collapsed, NFC; the volltext when the
    #   html is empty.
    # - gloss: nil, declared — Zeno's italics mix the German equivalents
    #   with grammatical labels, articles and Latin forms ("ganz wie",
    #   "eig. die", "Abl."), so no span marks THE gloss; the body carries
    #   all of it, never a guessed gloss.
    #
    # Deliberately unmined (declared): the author/work abbreviations in the
    # bodies (Cic. Mil. 15, Verg., Corp. inscr. Lat. 1, 30) are print
    # citations without a machine-readable target; "s." cross-references
    # stay body text.
    class GeorgesJsonParser
      ARRAY_KEY = "eintraege"
      HEAD_MAX = 4096
      ENVELOPE_HEAD = /\A\s*\{(?<members>.*?),?\s*"#{ARRAY_KEY}"\s*:\s*\[/mn
      TRAILER = /\s*\}\s*/n
      PARAGRAPH = %r{</p\s*>|<br\s*/?>}i
      TAG = /<[^>]+>/
      LANGUAGE = "lat"
      private_constant :ARRAY_KEY, :HEAD_MAX, :ENVELOPE_HEAD, :TRAILER, :PARAGRAPH, :TAG

      # The envelope facts of one part file: its part number and the part
      # total it declares.
      Envelope = Data.define(:teil, :teile)

      def envelope(path)
        head_and_offset(path).first
      end

      # Yields one DictionaryEntry per element, in file order.
      def each_entry(path)
        return enum_for(:each_entry, path) unless block_given?

        _envelope, offset = head_and_offset(path)
        SourceRead.binary_file(path) do |io|
          JsonArraySplitter.new(path, offset: offset, trailer: TRAILER).each do |off, length|
            yield build(parse_element(io, off, length, path), path)
          end
        end
      rescue JsonArraySplitter::Error => e
        raise Nabu::ParseError, "georges-json: #{e.message}"
      end

      private

      def head_and_offset(path)
        head = SourceRead.binary_file(path) { |io| io.read(HEAD_MAX).to_s }
        match = head.match(ENVELOPE_HEAD)
        raise Nabu::ParseError, "georges-json: #{path}: no \"#{ARRAY_KEY}\" array opening the envelope" unless match

        members = JSON.parse("{#{match[:members]}}")
        teil = members["teil"]
        teile = members["teile"]
        unless teil.is_a?(Integer) && teile.is_a?(Integer) && teil.between?(1, teile)
          raise Nabu::ParseError, "georges-json: #{path}: envelope teil/teile malformed (#{members.inspect})"
        end

        [Envelope.new(teil: teil, teile: teile), match.end(0) - 1]
      rescue JSON::ParserError => e
        raise Nabu::ParseError, "georges-json: #{path}: malformed envelope head: #{e.message}"
      end

      def parse_element(io, offset, length, path)
        text = SourceRead.utf8_at(io, offset: offset, length: length, label: "georges-json: #{path}")
        record = JSON.parse(text)
        unless record.is_a?(Hash)
          raise Nabu::ParseError,
                "georges-json: #{path}: element at byte #{offset} is not an object"
        end

        record
      rescue JSON::ParserError => e
        raise Nabu::ParseError, "georges-json: #{path}: malformed element at byte #{offset}: #{e.message}"
      end

      def build(record, path)
        id = required(record, "id", path)
        lemma = required(record, "lemma", path)
        headword = Normalize.nfc(required(record, "lemma_sauber", path).strip)
        Nabu::DictionaryEntry.new(
          entry_id: id, key_raw: Normalize.nfc(lemma), language: LANGUAGE,
          headword: headword,
          headword_folded: Normalize.search_form(headword, language: LANGUAGE),
          gloss: nil,
          body: body(record, id, path)
        )
      end

      def required(record, key, path)
        value = record[key]
        unless value.is_a?(String) && !value.strip.empty?
          raise Nabu::ParseError, "georges-json: #{path}: record #{record['id'].inspect} without #{key}"
        end

        value
      end

      def body(record, id, path)
        html = record["html"].to_s
        lines = if html.strip.empty?
                  [plain(record["volltext"].to_s)]
                else
                  html.split(PARAGRAPH).map { |chunk| plain(chunk) }
                end
        text = lines.reject(&:empty?).join("\n")
        raise Nabu::ParseError, "georges-json: #{path}: record #{id} has an empty article" if text.empty?

        text
      end

      # Tags become spaces (Zeno's markup often abuts a word on a tag —
      # "salutaris<i>bei</i>"), then the spaces that opens up before
      # punctuation and inside parentheses close again.
      def plain(html)
        text = CGI.unescapeHTML(html.gsub(TAG, " ")).gsub(/\s+/, " ")
        Normalize.nfc(text.gsub(/\s+([,.;:)\]])/, '\1').gsub(/([(\[])\s+/, '\1').strip)
      end
    end
  end
end
