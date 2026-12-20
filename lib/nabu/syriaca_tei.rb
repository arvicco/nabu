# frozen_string_literal: true

require "nokogiri"
require_relative "normalize"

module Nabu
  # The shared reading of Syriaca.org's authority TEI (srophe/syriaca-data):
  # one record per file, named by its numeric id, under data/<kind>/tei/.
  # Read-only on canonical. Used by Nabu::SyriacaPlaces and
  # Nabu::SyriacaPersons.
  module SyriacaTei
    NS = { "t" => "http://www.tei-c.org/ns/1.0" }.freeze

    PLACES_DIR = File.join("data", "places", "tei").freeze
    PERSONS_DIR = File.join("data", "persons", "tei").freeze
    # Two work collections, disjoint id ranges: the hagiography catalogue
    # (BHSE) directly under works/tei, the New Handbook of Syriac
    # Literature under works/tei/nhsl/tei.
    WORKS_DIRS = [File.join("data", "works", "tei"), File.join("data", "works", "tei", "nhsl", "tei")].freeze

    # Upstream keeps a stray non-numbered file beside the records
    # (persons/tei/test, a copy of record 10) and editor project files
    # (*.xpr): only "<n>.xml" is a record.
    RECORD_FILE = /\A(\d+)\.xml\z/

    HEADWORD = "#syriaca-headword"

    module_function

    # [[id, path], …] for the records under workdir/+dir+, id order.
    def records(workdir, dir)
      found = Dir[File.join(workdir, dir, "*.xml")].filter_map do |path|
        id = File.basename(path)[RECORD_FILE, 1]
        [id, path] if id
      end
      found.sort_by { |id, _path| id.to_i }
    end

    def parse(path)
      Nokogiri::XML(File.read(path, encoding: "UTF-8"))
    end

    # A name element's text: every descendant text node joined, whitespace
    # squeezed (persName carries forename/addName children on their own
    # lines), NFC.
    def text_of(node)
      Nabu::Normalize.nfc(node.xpath(".//text()").map(&:text).join.gsub(/\s+/, " ").strip)
    end

    # The language's base subtag ("syr-Syrj" → "syr", "en-x-gedsh" → "en").
    def lang(node)
      node["xml:lang"].to_s.split("-").first
    end

    def headword?(node)
      node["srophe:tags"].to_s.split.include?(HEADWORD)
    end

    # The +language+ headword among +nodes+, else the first non-empty name
    # in that language; nil when the record has none.
    def headword(nodes, language)
      in_language = nodes.select { |node| lang(node) == language }
      [in_language.find { |node| headword?(node) }, *in_language]
        .compact.map { |node| text_of(node) }.find { |text| !text.empty? }
    end
  end
end
