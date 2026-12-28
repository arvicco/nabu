# frozen_string_literal: true

require "digest"

require_relative "builder_write"

module Nabu
  module Store
    # The distinct findspot texts of the id-less documents (migration 082):
    # what the place card's unlinked tail reads (Query::Place#unlinked)
    # instead of walking the id-less findspot index whole at each call.
    #
    # == What a row is
    #
    # One row per (source, folded text): the four captured findspot texts
    # (TEXT_PATHS), each lowered by SQLite's lower() exactly as the card's
    # walk lowers them and joined by SEPARATOR, with the number of live
    # documents of the source that carry no Pleiades id and exactly those
    # texts. A document's texts contain a term when their joined form does
    # (a term never carries the separator — the reader walks the index for
    # one that does), so summing the matching rows' documents per source is
    # the walk's count to the document.
    #
    # == Staleness
    #
    # The stamps record the builder's code and, per source, its live
    # document count at the build (source_aggregates, kept at write time).
    # A sync whose load changed the source drops its stamp
    # (source_changed!, called by the sync runner, the prepared strata's
    # seam). #stamped answers the sources whose rows are current — stamp
    # present, count unchanged — and the reader walks the index, for the
    # others only; a table built by other code, or not built, is read as
    # absent and the reader walks as before.
    #
    # == Cost
    #
    # One grouped read of the id-less findspot index (migration 060's
    # partial expression index holds the lowered texts): about a second on
    # the live library, about 86,000 rows written. rebuild! is wholesale;
    # refresh! is the same (cheap enough that no tail is kept).
    module FindspotTexts
      TABLE = :findspot_texts
      STAMPS = :findspot_texts_stamps

      # The captured findspot-text paths the card's unlinked tail matches.
      TEXT_PATHS = ["$.place.ancient", "$.place.modern", "$.place.settlement", "$.findspot"].freeze
      ID_PATH = "$.place.pleiades"
      # The unit separator: joins the four lowered texts of one document.
      SEPARATOR = "\u001f"

      # The files whose code decides the rows: an edit to any of them
      # makes the table unusable until the next build.
      CODE_FILES = %w[store/findspot_texts.rb].freeze

      Summary = Data.define(:rows, :documents, :sources, :seconds)

      module_function

      def available?(catalog)
        catalog.table_exists?(TABLE) && catalog.table_exists?(STAMPS)
      end

      def rebuild!(catalog:)
        started = clock
        return nil unless available?(catalog)

        counts = live_counts(catalog)
        stamps = { "code" => code_digest, "built_at" => Time.now.utc.strftime("%Y-%m-%d") }
        catalog[:sources].select_map(:id).each { |id| stamps["source:#{id}"] = counts.fetch(id, 0).to_s }
        # A library without one id-less findspot text writes no row: that is
        # its honest build (the reader then answers nothing from the table).
        BuilderWrite.replace!(catalog, builder: "findspot texts", rows: -> { catalog[TABLE] }) do
          catalog[TABLE].delete
          catalog[TABLE].import(%i[source_id folded documents], distinct_texts(catalog))
          catalog[STAMPS].delete
          catalog[STAMPS].import(%i[key value], stamps.to_a)
        end
        summary(catalog, started)
      end

      def refresh!(catalog:) = rebuild!(catalog: catalog)

      # The sync seam: a load that changed the source drops its stamp, so
      # that source alone is walked live until the next build.
      def source_changed!(catalog, source_id)
        return unless catalog.table_exists?(STAMPS)

        catalog[STAMPS].where(key: "source:#{source_id}").delete
      end

      # The ids of the sources whose rows are current (class note,
      # "Staleness"), or nil when the table cannot be read: not built, or
      # built by other code.
      def stamped(catalog)
        return nil unless available?(catalog)

        stamps = catalog[STAMPS].to_hash(:key, :value)
        return nil unless stamps["code"] == code_digest

        counts = live_counts(catalog)
        stamps.filter_map do |key, value|
          next unless key.start_with?("source:")

          id = Integer(key.delete_prefix("source:"), 10)
          id if counts.fetch(id, 0).to_s == value
        end
      end

      # {source_id => documents} over the rows of +source_ids+ whose folded
      # text contains +term+ (lowered as the card lowers it).
      def counts(catalog, term, source_ids:)
        return {} if source_ids.empty?

        escaped = term.downcase.gsub(/[\\%_]/) { |ch| "\\#{ch}" }
        catalog[TABLE].where(source_id: source_ids)
                      .where(Sequel.like(:folded, "%#{escaped}%", { escape: "\\" }))
                      .group(:source_id).select(:source_id, Sequel.function(:sum, :documents).as(:documents))
                      .to_hash(:source_id, :documents)
      end

      def report_line(summary)
        return "findspot texts NOT BUILT — the catalogue has no findspot table (migrate first)" if summary.nil?

        "findspot texts built: #{summary.rows} distinct texts of #{summary.documents} id-less documents " \
          "over #{summary.sources} sources (#{summary.seconds.round(1)}s)"
      end

      # The grouped read: [source_id, folded, documents] per distinct text,
      # its terms written as the card's walk writes them (the partial index
      # of migration 060 holds the lowered texts and is read alone).
      def distinct_texts(catalog)
        texts = TEXT_PATHS.map { |path| json_field(path) }
        folded = Sequel.join(texts.map { |text| Sequel.function(:coalesce, Sequel.function(:lower, text), "") },
                             SEPARATOR)
        catalog[:documents].where(Sequel[:documents][:withdrawn] => false)
                           .where(json_field(ID_PATH) => nil)
                           .where(Sequel.|(*texts.map { |text| Sequel.~(text => nil) }))
                           .group(Sequel[:documents][:source_id], folded)
                           .select(Sequel[:documents][:source_id], folded.as(:folded),
                                   Sequel.function(:count).*.as(:documents))
      end

      def json_field(path)
        Sequel.function(:json_extract, Sequel[:documents][:metadata_json], path)
      end

      # {source_id => live documents} from the accounting rows kept at
      # write time (source_aggregates); {} where the table is absent.
      def live_counts(catalog)
        return {} unless catalog.table_exists?(:source_aggregates)

        catalog[:source_aggregates].select_hash(:source_id, :documents_count)
      end

      def summary(catalog, started)
        Summary.new(rows: catalog[TABLE].count, documents: catalog[TABLE].sum(:documents).to_i,
                    sources: catalog[TABLE].distinct.select(:source_id).count, seconds: clock - started)
      end

      def code_digest
        @code_digest ||= begin
          root = File.expand_path("..", __dir__)
          Digest::SHA256.hexdigest(CODE_FILES.map { |file| File.read(File.join(root, file)) }.join("\0"))[0, 16]
        end
      end

      def clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)

      private_class_method :distinct_texts, :json_field, :live_counts, :summary, :clock
    end
  end
end
