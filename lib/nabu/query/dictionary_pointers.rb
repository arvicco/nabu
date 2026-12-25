# frozen_string_literal: true

require "yaml"
require_relative "dictionary_language"

module Nabu
  module Query
    # Dictionary pointers (config/dictionary_pointers.yml): a language with
    # no dictionary of its own whose reader is served by a dictionary the
    # library files under ANOTHER code, because upstream tags it so — the
    # Ebla lexical lists' glossary, which Oracc tags Early Akkadian, answers
    # an Eblaite reader. Where a reader meets "no dictionary for this
    # language" (define's --lang, the MCP define lang, the language card,
    # the coverage yardstick's text-only list) the pointer names it.
    #
    # Read-side only: a pointer never moves a dictionary or its lect. A
    # target the catalog does not hold is skipped, so a pointer whose
    # targets are all absent says nothing.
    class DictionaryPointers
      DEFAULT_PATH = File.expand_path("../../../config/dictionary_pointers.yml", __dir__)

      Pointer = Data.define(:code, :name, :dictionaries, :note)
      Target = Data.define(:slug, :title, :language, :entries)

      def self.load(path = DEFAULT_PATH)
        raw = File.file?(path) ? (YAML.safe_load_file(path) || {}) : {}
        new(raw.fetch("pointers", nil) || {})
      end

      # The project's pointers, loaded once per process.
      def self.default
        @default ||= load
      end

      def initialize(rows)
        @pointers = rows.to_h do |code, row|
          row ||= {}
          dictionaries = Array(row["dictionaries"]).map(&:to_s).reject(&:empty?)
          raise ValidationError, "dictionary pointer #{code}: no dictionaries" if dictionaries.empty?

          [code.to_s, Pointer.new(code: code.to_s, name: row["name"] || code.to_s,
                                  dictionaries: dictionaries, note: row["note"].to_s.strip)]
        end
      end

      def codes = @pointers.keys

      # The pointer for +code+ (any spelling of its language), or nil.
      def for(code)
        return nil if code.nil?

        DictionaryLanguage.codes(code.to_s).each do |candidate|
          return @pointers[candidate] if @pointers.key?(candidate)
        end
        @pointers[code.to_s]
      end

      # The pointer's dictionaries the catalog holds, with live entry counts.
      def targets(catalog, code)
        pointer = self.for(code)
        return [] unless pointer && catalog.table_exists?(:dictionaries)

        catalog[:dictionaries].where(slug: pointer.dictionaries).order(:slug).map do |row|
          Target.new(slug: row[:slug], title: row[:title], language: row[:language],
                     entries: entry_count(catalog, row[:id]))
        end
      end

      # The precompiled census count when derived (the desk-commands law),
      # else the indexed live count of the one dictionary.
      def entry_count(catalog, dictionary_id)
        if catalog.table_exists?(:dictionary_stats)
          stats = catalog[:dictionary_stats].where(dictionary_id: dictionary_id).get(:entries)
          return stats if stats
        end
        catalog[:dictionary_entries].where(dictionary_id: dictionary_id, withdrawn: false).count
      end
      private :entry_count

      # The one line a reader is shown, or nil when nothing is held.
      # +open_with+: how the surface names its dictionary scope (the CLI's
      # "--dictionary ", the MCP tool's "dictionary=").
      def line(catalog, code, open_with: "--dictionary ")
        held = targets(catalog, code)
        return nil if held.empty?

        pointer = self.for(code)
        named = held.map { |target| "#{target.slug} (#{target.entries} entries)" }.join(", ")
        "no #{pointer.name} (#{pointer.code}) dictionary of its own — #{pointer.note}: #{named}; " \
          "open it with #{open_with}#{held.first.slug}"
      end
    end
  end
end
