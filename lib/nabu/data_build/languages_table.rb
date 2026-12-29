# frozen_string_literal: true

require "csv"
require "yaml"
require "zlib"

require_relative "csv_writer"
require_relative "builder"
require_relative "feature"
require_relative "../languages"

module Nabu
  module DataBuild
    # Every dataset ships languages.csv (CLDF LanguageTable nomenclature):
    # ID is Nabu's language code; Name/Glottocode/ISO639P3code come from the
    # feature's static Language declaration (registry.rb — verified against
    # the Glottolog cone when minted, never looked up at build time).
    #
    # A dataset whose tables carry a Language_ID column (the mul/ tables
    # above all) also lists every code those tables use, read back from the
    # written files, so each code resolves to a row of the dataset's own
    # language table. Those rows are named from the static declarations
    # first, else from the lect registry (nabu-lects lects.yml: the
    # anchor's name and Glottocode). ISO639P3code is filled only where it
    # is known: a two-letter registry code by its ISO 639-1 → 639-3 pair
    # (Nabu::Languages::ISO_639_1), a three-letter language anchor by its
    # own code (the registry's anchors are ISO 639 codes); a family code
    # (ISO 639-5) or a code the registry does not know leaves it empty, and
    # an unknown code keeps its row with the name empty — never guessed.
    class LanguagesTable
      FILENAME = "languages.csv"
      COLUMNS = %w[ID Name Glottocode ISO639P3code].freeze
      LANGUAGE_COLUMN = "Language_ID"
      LECTS_FILE = File.join("nabu-lects", "lects.yml")

      # Write languages.csv for +languages+ (Language values) into +dir+.
      # Returns the row count.
      def self.write(dir:, languages:)
        rows = languages.map do |language|
          { "ID" => language.id, "Name" => language.name,
            "Glottocode" => language.glottocode, "ISO639P3code" => language.iso639p3 }
        end
        CsvWriter.write(path: File.join(dir, FILENAME), columns: COLUMNS, rows: rows)
      end

      # The manifest resource entry for the table just written.
      def self.resource(count:)
        Resource.new(
          name: "languages", path: FILENAME, rows: count,
          fields: COLUMNS.map { |name| { name: name, type: "string" } },
          primary_key: ["ID"]
        )
      end

      # The sorted distinct non-empty codes in the Language_ID column of
      # every resource of +resources+ that declares one (plain or gzipped
      # CSV, every shard of a sharded resource).
      def self.codes_used(dir:, resources:)
        codes = {}
        resources.each do |resource|
          next unless Array(resource.fields).any? { |field| (field[:name] || field["name"]) == LANGUAGE_COLUMN }

          Array(resource.path).each do |path|
            each_row(File.join(dir, path)) do |row|
              code = row[LANGUAGE_COLUMN]
              codes[code] = true unless code.nil? || code.empty?
            end
          end
        end
        codes.keys.sort
      end

      def self.each_row(path, &)
        if path.end_with?(".gz")
          Zlib::GzipReader.open(path) { |gzip| CSV.new(gzip, headers: true).each(&) }
        else
          CSV.foreach(path, headers: true, encoding: Encoding::UTF_8, &)
        end
      end

      # The lect registry's anchors (code => record) under +canonical_dir+;
      # {} when the registry is not synced there.
      def self.registry_anchors(canonical_dir)
        path = File.join(canonical_dir.to_s, LECTS_FILE)
        return {} unless File.file?(path)

        (YAML.safe_load_file(path) || {}).fetch("anchors", nil) || {}
      end

      # One Language per code (class note).
      def self.languages_for(codes, anchors:)
        codes.map do |code|
          LANGUAGES.fetch(code) do
            anchor = anchors[code]
            Language.new(id: code, name: anchor&.fetch("name", nil), glottocode: anchor&.fetch("glottocode", nil),
                         iso639p3: iso639p3(code, anchor))
          end
        end
      end

      def self.iso639p3(code, anchor)
        return nil if anchor.nil?
        return Nabu::Languages::ISO_639_1[code] if code.match?(/\A[a-z]{2}\z/)
        return code if code.match?(/\A[a-z]{3}\z/) && anchor["kind"] != "family"

        nil
      end
      private_class_method :each_row, :iso639p3
    end
  end
end
