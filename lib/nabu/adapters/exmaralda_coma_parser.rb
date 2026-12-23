# frozen_string_literal: true

require "nokogiri"

require_relative "../errors"
require_relative "../normalize"
require_relative "source_read"

module Nabu
  module Adapters
    # The EXMARaLDA corpus-manager file (.coma) — the catalogue beside an
    # EXMARaLDA corpus: one <Communication> per text (its Description
    # keys, its Language, its Location, its Transcription files by
    # relative NSLink), one <Speaker> per person (sigle, name, sex).
    #
    # Description keys are numbered and named per corpus ("1a Genre" in
    # Kamas, "1 Genre" in Enets and Nenets; "3a Dialect" vs "3a Variety"),
    # so a field is found by the key's NAME after its number, never by the
    # number. "..." is the corpora's empty marker and mints nothing.
    class ExmaraldaComaParser
      Communication = Data.define(:name, :exb, :description, :languages, :location, :speakers)
      Catalogue = Data.define(:communications, :speakers)

      EMPTY = ["...", "…", ""].freeze
      KEY_NUMBER = /\A[0-9]+[a-z]?\s+/

      def self.parse(path) = new(path).parse

      # A Description key's name without its leading number ("1a Genre" →
      # "Genre").
      def self.field_name(key) = key.to_s.sub(KEY_NUMBER, "")

      def initialize(path)
        @path = path
      end

      def parse
        xml = Nokogiri::XML(SourceRead.utf8_file(@path, label: "coma")) { |config| config.strict.nonet.huge }
        speakers = xml.xpath("//CorpusData/Speaker").to_h { |speaker| [speaker["Id"], speaker_of(speaker)] }
        communications = xml.xpath("//CorpusData/Communication").map { |node| communication_of(node, speakers) }
        Catalogue.new(communications: communications, speakers: speakers)
      rescue Nokogiri::XML::SyntaxError => e
        raise Nabu::ParseError, "#{@path}: not well-formed coma (#{e.message})"
      end

      private

      def communication_of(node, speakers)
        exb = node.xpath("Transcription/NSLink").map { |link| link.text.strip }.find { |rel| rel.end_with?(".exb") }
        Communication.new(
          name: node["Name"].to_s,
          exb: exb,
          description: keys(node.at_xpath("Description")).merge(keys(node.at_xpath("Setting/Description"))),
          languages: node.xpath("Language/LanguageCode").map { |code| code.text.strip }.reject(&:empty?),
          location: keys(node.at_xpath("Location/Description")),
          speakers: node.xpath("Setting/Person").filter_map { |person| speakers[person.text.strip] }
        )
      end

      def speaker_of(node)
        {
          "sigle" => value(node.at_xpath("Sigle")&.text),
          "name" => value(node.at_xpath("Pseudo")&.text),
          "sex" => value(node.at_xpath("Sex")&.text),
          "l1" => node.xpath("Language[@Type='L1']/LanguageCode").map { |code| code.text.strip }.reject(&:empty?)
        }.reject { |_key, field| field.nil? || field == [] }
      end

      # {"Genre" => "flk", …} — the key name without its number, the value
      # NFC; "..." and blank values mint nothing. The first key of a name
      # answers (a repeated name keeps its first value).
      def keys(description)
        return {} if description.nil?

        description.xpath("Key").each_with_object({}) do |key, fields|
          name = self.class.field_name(key["Name"])
          text = value(key.text)
          fields[name] ||= text if text
        end
      end

      def value(text)
        return nil if text.nil?

        stripped = Normalize.nfc(text).strip
        EMPTY.include?(stripped) ? nil : stripped
      end
    end
  end
end
