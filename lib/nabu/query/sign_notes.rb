# frozen_string_literal: true

require "json"
require "yaml"

require_relative "../config"
require_relative "../normalize"

module Nabu
  module Query
    # What the generic sign card (Query::UnicodeCard) adds from the library
    # itself, beside the character database:
    #
    # - +translingual+ — the sign's Translingual character entry of English
    #   Wiktionary (the wiktionary-mul shelf): its definition verbatim, and
    #   the letter's names, value and descent where the definition states
    #   them (the annotations Nabu::TranslingualCharacter read at parse
    #   time), with the shelf named. [] when the shelf is not loaded or has
    #   no entry for the sign.
    # - +texts+ — the held texts about the sign's writing system
    #   (config/sign_texts.yml, keyed by the script code): In Lebor Ogaim
    #   for ogham, the Old English Rune Poem for the runes, opened at the
    #   rune's own stanza where the poem has one — and the Norwegian and
    #   Icelandic Rune Poems likewise — with the stanza's text and, where the
    #   held passage carries one, its translation. A text the catalogue does
    #   not hold is not linked.
    #
    # One code path: the command line, the assistant tool and the sign
    # screen all read the card UnicodeCard builds from here.
    class SignNotes
      Translingual = Data.define(:urn, :headword, :definition, :names, :values, :descent, :source,
                                 :source_label)
      TextLink = Data.define(:title, :urn, :passage, :note, :stanza, :translation)

      SHELF = "wiktionary-mul"
      SHELF_LABEL = "English Wiktionary, Translingual section"
      LANGUAGE = "mul"
      TEXTS_CONFIG = File.join(Nabu::Config::PROJECT_ROOT, "config", "sign_texts.yml")

      # const: display cap — a sign with several Translingual records
      # (homographs by etymology) shows this many; a render choice.
      ENTRY_CAP = 3

      # The configured texts by script code (memoized; the file is static).
      def self.texts_config
        @texts_config ||= YAML.safe_load_file(TEXTS_CONFIG).fetch("scripts", {}).freeze
      end

      # +catalog+: the catalogue handle (nil = no notes).
      def initialize(catalog:)
        @catalog = catalog
      end

      def translingual(glyph)
        dictionary = shelf_id or return []
        folded = Nabu::Normalize.search_form(glyph, language: LANGUAGE)
        folded = glyph if folded.empty?
        rows = @catalog[:dictionary_entries].where(dictionary_id: dictionary, headword_folded: folded,
                                                   headword: glyph, withdrawn: false)
                                            .order(:id).limit(ENTRY_CAP).all
        rows.map { |row| entry(row) }
      end

      def texts(glyph:, script_code:)
        return [] if @catalog.nil? || script_code.nil?

        Array(self.class.texts_config[script_code]).filter_map do |text|
          urn = text.fetch("urn")
          next unless held?(urn)

          line = text.fetch("stanzas", {})[glyph]
          row = line && passage_row("#{urn}:#{line}")
          TextLink.new(title: text.fetch("title"), urn: urn, passage: row && row[:urn], note: text["note"],
                       stanza: row && row[:text], translation: row && parse(row[:annotations_json])["translation"])
        end
      end

      # The command line's lines for the notes (both of the card's
      # renderers print these).
      def self.text_lines(translingual:, texts:)
        lines = []
        translingual.each do |row|
          lines << "" << "Wiktionary (Translingual): #{row.definition}"
          lines << "  name: #{row.names.join(' · ')}" if row.names.any?
          lines << "  value: #{row.values.join(' · ')}" if row.values.any?
          lines << "  descent: #{row.descent}" if row.descent
          lines << "  — #{row.source_label} (#{row.source})"
        end
        unless texts.empty?
          lines << "" << "texts about the script:"
          texts.each do |text|
            lines << "  #{text.title} — #{text.note}"
            lines << "    “#{text.stanza}”" if text.stanza
            lines << "    translated: #{text.translation}" if text.translation
            lines << "    read: nabu show #{text.passage || text.urn}#{' (its stanza)' if text.passage}"
          end
        end
        lines
      end

      private

      def shelf_id
        return nil unless @catalog&.table_exists?(:dictionaries) && @catalog.table_exists?(:dictionary_entries)

        @catalog[:dictionaries].where(slug: SHELF).get(:id)
      end

      def entry(row)
        notes = parse(row[:annotations_json])
        Translingual.new(urn: row[:urn], headword: row[:headword], definition: row[:gloss],
                         names: Array(notes["letter_name"]), values: Array(notes["letter_value"]),
                         descent: Array(notes["descent"]).first, source: SHELF, source_label: SHELF_LABEL)
      end

      def parse(json)
        json ? JSON.parse(json) : {}
      rescue JSON::ParserError
        {}
      end

      def held?(urn)
        return false unless @catalog.table_exists?(:documents)

        !@catalog[:documents].where(urn: urn, withdrawn: false).empty? || passage?(urn)
      end

      def passage?(urn)
        @catalog.table_exists?(:passages) && !@catalog[:passages].where(urn: urn, withdrawn: false).empty?
      end

      def passage_row(urn)
        return nil unless @catalog.table_exists?(:passages)

        @catalog[:passages].where(urn: urn, withdrawn: false).select(:urn, :text, :annotations_json).first
      end
    end
  end
end
