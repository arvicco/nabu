# frozen_string_literal: true

require "csv"
require "date"
require "json"
require_relative "../version"

module Nabu
  module Query
    # A concordance taken away (`concord --format csv|jsonl --out FILE`, the
    # assistant's `format`): one row per line, and a manifest saying what
    # the file is — the query, the filters, the sort and sample, the
    # library state it was read from, the total, the date, and the
    # licences and sources of the rows it holds. The manifest's +rows+
    # equals the file's row count; +total+ is the concordance's total
    # (+total_bounded+ when that total is a floor), so a file holding
    # every match carries rows == total.
    #
    # Contexts are written without the terminal's alignment padding (the
    # spaces before a short left context and after a short right one); the
    # ellipsis marking clipped context stays, so a reader of the file sees
    # what was cut.
    module ConcordExport
      # const: the file formats — code, not corpus
      FORMATS = %w[csv jsonl].freeze
      # const: the file's columns, in order — code, not corpus
      COLUMNS = %w[urn source language license_class date_from date_to left keyword right tier].freeze
      # The manifest's shape version (its nabu_concordance key).
      # const: a contract version — code, not corpus
      SCHEMA_VERSION = 1

      module_function

      # The format named by +format+, or inferred from +path+'s extension
      # (csv when neither says); an unknown one raises naming the choices.
      def format_for(format, path)
        name = format.to_s.strip.downcase
        name = File.extname(path.to_s).delete_prefix(".").downcase if name.empty?
        name = "csv" if name.empty?
        return name if FORMATS.include?(name)

        raise Nabu::Error, "unknown concordance format #{name.inspect} (choose from #{FORMATS.join(', ')})"
      end

      # One Hash per row, the COLUMNS in order.
      def records(rows)
        rows.map do |row|
          { "urn" => row.urn, "source" => row.source, "language" => row.language,
            "license_class" => row.license_class, "date_from" => row.date_from, "date_to" => row.date_to,
            "left" => row.left.sub(/\A +/, ""), "keyword" => row.keyword, "right" => row.right.sub(/ +\z/, ""),
            "tier" => row.tier }
        end
      end

      def serialize(rows, format)
        format == "jsonl" ? jsonl(rows) : csv(rows)
      end

      def csv(rows)
        CSV.generate do |out|
          out << COLUMNS
          records(rows).each { |record| out << record.values_at(*COLUMNS) }
        end
      end

      def jsonl(rows)
        records(rows).map { |record| "#{JSON.generate(record)}\n" }.join
      end

      # The manifest Hash. +page+ is the Concord::Page the rows came from;
      # +library_state+ an Ops::LibraryState::State (or nil); +request+ the
      # query, lemma, filters, sort, sample, seed and width asked for.
      def manifest(page:, request:, library_state:, format:, file: nil, date: Date.today)
        rows = page.rows
        {
          "nabu_concordance" => SCHEMA_VERSION,
          "date" => date.iso8601,
          "nabu_version" => Nabu::VERSION,
          "library_state" => library_state && { "id" => library_state.id,
                                                "recorded" => library_state.since&.iso8601 },
          "query" => request[:query], "lemma" => request[:lemma],
          "filters" => request.fetch(:filters, {}).compact.transform_keys(&:to_s),
          "sort" => page.sort || "corpus", "sample" => request[:sample], "seed" => page.seed,
          "width" => request[:width],
          "total" => page.total, "total_bounded" => page.bounded, "rows" => rows.size,
          "format" => format, "file" => file && File.basename(file), "columns" => COLUMNS,
          "licences" => tally(rows.map(&:license_class)), "sources" => tally(rows.map(&:source)),
          "notes" => page.notes
        }.compact
      end

      def tally(values)
        values.compact.tally.sort.to_h
      end

      # The manifest's path beside +path+.
      def manifest_path(path)
        "#{path}.manifest.json"
      end
    end
  end
end
