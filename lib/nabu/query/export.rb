# frozen_string_literal: true

require "json"
require_relative "language_aliases"

module Nabu
  module Query
    # `nabu export`: stream the corpus out in a durable, tool-agnostic form
    # (maintenance §7 — exit formats are first-class; the data must survive the
    # code). Two formats in v1:
    #
    #   plain  one passage per line, internal newlines collapsed to spaces.
    #   jsonl  one JSON object per line: urn, language, text, text_normalized,
    #          annotations. `annotations` is the PARSED annotations_json, so the
    #          line carries a real nested object — never a double-encoded string.
    #
    # CoNLL-U is deferred to the enrichment phase (it needs the token model);
    # the CLI rejects `--format conllu` with that message.
    #
    # == Streaming, always
    #
    # The corpus is ~238k passages, so #run NEVER materializes: it returns an
    # Enumerator that pulls rows from the Sequel dataset one at a time and emits
    # already-serialized lines. `.first(n)` or `.lazy` consume only what they
    # take. The CLI writes each line as it arrives (no join).
    #
    # Same corpus-visibility rules as Search: only non-withdrawn passages of
    # non-withdrawn documents, with the same effective-license semantics
    # (document override coalesced over source class) and exact-class filter.
    class Export
      # const: the implemented serializers — falsified by code change, not corpus growth
      FORMATS = %w[plain jsonl].freeze

      def initialize(catalog:)
        @catalog = catalog
      end

      # Return an Enumerator of serialized lines (Strings, no trailing newline).
      # +format+ is "plain" or "jsonl"; +lang+/+license+/+source+ (P22-1,
      # one source slug) are optional filters. +sources+ (P37-8, `--axis`) is the
      # multi-source generalization of +source+: an axis expands to its member
      # slugs and the stream is scoped to `slug IN (...)`, AND-composing with
      # +source+; an empty list is no filter.
      def run(format:, lang: nil, license: nil, source: nil, sources: nil)
        serialize = serializer(format)
        dataset = export_dataset(lang: lang, license: license, source: source, sources: sources)
        Enumerator.new do |yielder|
          dataset.each { |row| yielder << serialize.call(row) }
        end
      end

      private

      def serializer(format)
        case format
        when "plain" then method(:serialize_plain)
        when "jsonl" then method(:serialize_jsonl)
        else raise ArgumentError, "unknown export format: #{format.inspect}"
        end
      end

      # Plain text: collapse any internal newline runs to a single space so one
      # passage stays on one line, then trim edges.
      def serialize_plain(row)
        row.fetch(:text).gsub(/\s*\n+\s*/, " ").strip
      end

      def serialize_jsonl(row)
        annotations, error = parse_annotations(row.fetch(:annotations_json))
        record = {
          urn: row.fetch(:urn),
          language: row.fetch(:language),
          text: row.fetch(:text),
          text_normalized: row.fetch(:text_normalized),
          annotations: annotations
        }
        record[:annotations_error] = error if error
        JSON.generate(record)
      end

      # annotations_json is stored as canonical JSON (default "{}"); parse it so
      # the emitted line carries a JSON object, not a quoted string. A NULL or
      # blank column degrades to an empty object. Returns [annotations, error]:
      # unparseable JSON exports {} PLUS an explicit error note on the line
      # (H9, P35-6 — the skip-with-note rule; a silent {} would read as "this
      # passage has no annotations", which is not what the store says).
      def parse_annotations(json)
        return [{}, nil] if json.nil? || json.strip.empty?

        [JSON.parse(json), nil]
      rescue JSON::ParserError
        [{}, "stored annotations_json is invalid JSON — annotations skipped"]
      end

      # Live passages (passage and its document both non-withdrawn), optionally
      # filtered by language and effective license class, in stable primary-key
      # order (index-backed, so the stream never buffers a sort).
      def export_dataset(lang:, license:, source: nil, sources: nil)
        dataset = @catalog[:passages]
                  .join(:documents, id: Sequel[:passages][:document_id])
                  .join(:sources, id: Sequel[:documents][:source_id])
                  .where(Sequel[:passages][:withdrawn] => false,
                         Sequel[:documents][:withdrawn] => false)
        dataset = dataset.where(Sequel[:sources][:slug] => source) if source
        dataset = dataset.where(Sequel[:sources][:slug] => sources) if sources && !sources.empty?
        dataset = dataset.where(Sequel[:passages][:language] => Nabu::Query::LanguageAliases.variants(lang)) if lang
        dataset = dataset.where(license_expr => license) if license
        dataset.select(*columns).order(Sequel[:passages][:id])
      end

      # Effective license class: document override wins over source class (P1-3).
      def license_expr
        Sequel.function(:coalesce,
                        Sequel[:documents][:license_override],
                        Sequel[:sources][:license_class])
      end

      def columns
        [
          Sequel[:passages][:urn],
          Sequel[:passages][:language],
          Sequel[:passages][:text],
          Sequel[:passages][:text_search].as(:text_normalized),
          Sequel[:passages][:annotations_json]
        ]
      end
    end
  end
end
