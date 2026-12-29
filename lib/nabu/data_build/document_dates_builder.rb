# frozen_string_literal: true

require "digest"

require_relative "../errors"
require_relative "../config"
require_relative "../source_registry"
require_relative "builder"
require_relative "csv_writer"

module Nabu
  module DataBuild
    # The mul/document-dates builder (P73-7) — the dating layer,
    # published. One row per dated document_axes row: normalized signed
    # year bounds (negative = BCE, astronomical convention), the
    # precision marker where a lane records one, and the VERBATIM
    # upstream dating string (date_raw) — the honesty column that lets a
    # consumer see what the normalization was made from. An open-ended
    # bound stays empty; nothing is ever invented. Date_Class says what
    # the years date (document_axes.date_class): the text's composition,
    # the artifact/witness, or a print edition — the catalogue keeps an
    # edition year only where nothing else dates the text, and without
    # the class a consumer would read it as a dating (NOTES).
    #
    # == The license slice (owner ruling 2026-08-11)
    #
    # CC BY-SA 4.0, one carve-out dataset (the share-alike lanes — edh,
    # tla-hf, aes, elephantine, ceipom, imp — ride inside it). Only open-
    # and attribution-class documents publish; the nc slices (ebl,
    # openiti, iip, ...) AND the ODbL lane (rundata — a copyleft class of
    # its own, incompatible with CC) are excluded row-by-row and censused
    # in nabu.eval.
    #
    # == Provenance
    #
    # The catalog's dating projection is the source of truth at URN grain
    # (the mul/lect-assignments posture — no cone shas are load-bearing);
    # the recipe embeds the published-slice sha256. The regnal-year
    # precision upgrade (owner-ruled 2026-08-11, the P73-6 scout) lands here automatically
    # on a re-derive once ruled.
    class DocumentDatesBuilder
      FILENAME = "document-dates.csv"
      COLUMNS = %w[ID URN Not_Before Not_After Precision Date_Class Date_Raw Source].freeze

      # A row written before the catalogue required the class reads as the
      # artifact date it then meant (migration 059).
      ARTIFACT_CLASS = "artifact"

      NOTES = <<~NOTES.strip
        ## What a date is a date of (`Date_Class`)

        Every row says what its years date. `composition`: when the text was
        composed or written by its author, as the source or an attributed
        authority states it. `artifact`: the date the source asserts of the
        object or witness itself (a tablet, an inscription, a manuscript, a
        dated charter). `edition`: the year of the printed edition the text
        was taken from, carried only where nothing else dates the text; it
        dates the print, never the composition, and a nineteenth-century
        year on a classical text is an edition year of this kind. Filter on
        the class before reading the years as a dating of the text.
      NOTES

      PUBLISHABLE_LICENSE_CLASSES = %w[open attribution].freeze

      OVERVIEW =
        "When was each ancient document written? This dataset publishes Nabu's normalized " \
        "answer across its whole multilingual catalog: for each dated document (cited by its " \
        "stable URN), the year span the corpus's own dating resolves to — signed years, " \
        "negative for BCE — together with the verbatim upstream dating string it was derived " \
        "from, so every normalization can be checked against its source. Time-series and " \
        "period-stratified corpus work gets one uniform dating table instead of a dozen " \
        "per-corpus conventions."

      def initialize(registry: nil)
        @registry = registry
      end

      def build(catalog:, out_dir:)
        raise Error, "mul/document-dates needs the catalog open — the projection lives there" if catalog.nil?

        rows, census, published_slugs, digest = published_rows(catalog)
        count = CsvWriter.write(path: File.join(out_dir, FILENAME), columns: COLUMNS, rows: rows)
        BuildResult.new(
          resources: [resource(count)],
          recipe: recipe(digest),
          citations: citations(published_slugs),
          evaluation: census,
          overview: OVERVIEW,
          notes: NOTES
        )
      end

      private

      def published_rows(catalog)
        sources = catalog[:sources].select_hash(:id, %i[slug license_class])
        state = { rows: [], excluded: Hash.new(0), slugs: {}, dated: 0, classes: Hash.new(0),
                  seq: Hash.new(0), sha: Digest::SHA256.new }
        each_dated_row(catalog) do |row|
          state[:dated] += 1
          slug, license_class = sources[row[:source_id]]
          unless PUBLISHABLE_LICENSE_CLASSES.include?(license_class)
            state[:excluded][license_class] += 1
            next
          end

          publish(state, row, slug)
        end
        census = { "dated_axis_rows" => state[:dated], "published_rows" => state[:rows].size,
                   "excluded_rows" => state[:excluded].sort_by { |reason, _| reason.to_s }.to_h,
                   "published_rows_by_date_class" => state[:classes].sort.to_h }
        [state[:rows], census, state[:slugs].keys.sort, state[:sha].hexdigest]
      end

      # Upstream dates only (P122-1): a silver estimate is never published.
      def each_dated_row(catalog, &)
        upstream = Store::SilverDates.upstream(catalog[:document_axes])
        upstream
          .where(Sequel.~(not_before: nil) | Sequel.~(not_after: nil))
          .join(:documents, id: :document_id)
          .where(withdrawn: false)
          .select(Sequel[:documents][:urn], Sequel[:documents][:source_id],
                  Sequel[:document_axes][:not_before], Sequel[:document_axes][:not_after],
                  Sequel[:document_axes][:precision], Sequel[:document_axes][:date_raw],
                  Sequel.function(:coalesce, Sequel[:document_axes][:date_class], ARTIFACT_CLASS).as(:date_class))
          .order(Sequel[:documents][:urn], Sequel[:document_axes][:id])
          .paged_each(&)
      end

      # A document may carry several dated axis rows (multi-lane sources);
      # the per-URN sequence keeps IDs deterministic under the (urn, axis
      # id) export order.
      def publish(state, row, slug)
        state[:slugs][slug] = true
        seq = (state[:seq][row[:urn]] += 1)
        id = seq == 1 ? CsvWriter.mint_id(row[:urn]) : CsvWriter.mint_id(row[:urn], seq.to_s)
        state[:classes][row[:date_class]] += 1
        state[:sha] << [row[:urn], row[:not_before], row[:not_after],
                        row[:precision], row[:date_class], row[:date_raw]].join("\x1f") << "\n"
        state[:rows] << { "ID" => id, "URN" => row[:urn],
                          "Not_Before" => row[:not_before], "Not_After" => row[:not_after],
                          "Precision" => row[:precision], "Date_Class" => row[:date_class],
                          "Date_Raw" => row[:date_raw],
                          "Source" => slug }
      end

      def resource(count)
        fields = COLUMNS.map do |name|
          { name: name, type: %w[Not_Before Not_After].include?(name) ? "integer" : "string" }
        end
        Resource.new(name: "document_dates", path: FILENAME, rows: count,
                     fields: fields, primary_key: ["ID"])
      end

      def recipe(digest)
        "document-dates v2: project dated document_axes rows at URN grain with their date_class " \
          "(artifact | composition | edition; silver estimates never), license classes " \
          "#{PUBLISHABLE_LICENSE_CLASSES.join('+')} only, ordered (urn, axis row); " \
          "published-slice sha256=#{digest}"
      end

      def citations(published_slugs)
        registry = @registry || Nabu::SourceRegistry.load(Nabu::Config.load.sources_path)
        published_slugs.filter_map do |slug|
          entry = registry[slug]
          next nil if entry.nil?

          manifest = entry.manifest
          Citation.new(key: slug, type: "misc",
                       fields: { "title" => manifest.name, "howpublished" => manifest.upstream_url,
                                 "note" => "license: #{manifest.license}" })
        end
      end
    end
  end
end
