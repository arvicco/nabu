# frozen_string_literal: true

require_relative "../store/passage_strata"

module Nabu
  module Store
    # The question-time check of the prepared strata (PassageStrata.state)
    # without re-reading every source's dates, for the passage sample's
    # draw. Kept beside the sample, out of store/passage_strata.rb: the
    # strata's code stamp covers the files that decide a passage's keys
    # (PassageStrata::CODE_FILES), and how a draw checks the stamps decides
    # none — an edit there would leave the built strata unusable until the
    # next build.
    #
    # PassageStrata.state recomputes each source's stamp, and its dates
    # part — a checksum of the source's document-grain date rows — groups
    # every date row of the library by source through the documents
    # table: about two seconds. Here the whole table's row count and sum
    # of the same per-row mix are read in one pass over the date rows
    # alone (no join; a fraction of that); when they equal the stored
    # stamps' parts added up (plus the current parts of the few sources
    # left unstamped, read for those sources alone), no stamped source's
    # dates moved, and the stored parts stand in for the recomputed ones.
    # Any difference — a date moved anywhere, or rows the sum cannot place
    # — takes PassageStrata.state as it is. Like the per-source checksum
    # itself, an exact cancellation of two changes is not told apart.
    module PassageStrata
      module_function

      # PassageStrata.state's answer, the stored date parts standing in
      # when the date rows are unchanged as a whole (module note).
      def quick_state(catalog)
        return state(catalog) unless available?(catalog)

        stored = catalog[STAMPS].to_hash(:key, :value)
        cap = stored["cap"]&.to_i
        return state(catalog) unless cap && stored["code"] == code_digest

        dates = stored_dates(catalog, stored) or return state(catalog)
        now = source_stamps_with(catalog, dates)
        ids = now.reject { |key, value| stored[key] == value }.keys + (stored.keys.grep(/\Asource:/) - now.keys)
        ids = ids.map { |key| Integer(key.delete_prefix("source:")) }
        slugs = catalog[:sources].where(id: ids).to_hash(:id, :slug)
        stale = ids.map { |id| [id, slugs[id]] }.sort_by { |id, slug| [slug.to_s, id] }
        State.new(ready: true, reason: nil, cap: cap, stale: stale)
      end

      # { source_id => dates part } taken from the stored stamps for every
      # stamped source, read now for the unstamped ones — or nil when the
      # date rows as a whole do not add up to them (module note).
      def stored_dates(catalog, stored)
        return nil unless catalog.table_exists?(:document_axes)

        present = catalog[:sources].select_map(:id)
        stamped = present.select { |id| stored.key?("source:#{id}") }
        parts = stamped.to_h { |id| [id, stored.fetch("source:#{id}").rpartition("|").last] }
        unstamped = present - stamped
        parts.merge!(dates_checksums_of(catalog, unstamped)) unless unstamped.empty?
        rows, sum = parts.values.reject(&:empty?).map { |part| part.split(":").map { |n| Integer(n) } }.transpose
                         .map(&:sum)
        whole = date_rows(catalog[:document_axes]).select(Sequel.function(:count).*.as(:rows),
                                                          Sequel.function(:sum, date_mix).as(:sum)).first
        whole[:rows].to_i == rows.to_i && whole[:sum].to_i == sum.to_i ? parts : nil
      rescue ArgumentError
        nil
      end

      # dates_checksums for +source_ids+ alone.
      def dates_checksums_of(catalog, source_ids)
        date_rows(catalog[:document_axes].join(:documents, id: Sequel[:document_axes][:document_id]))
          .where(Sequel[:documents][:source_id] => source_ids)
          .group(Sequel[:documents][:source_id])
          .select(Sequel[:documents][:source_id], Sequel.function(:count).*.as(:rows),
                  Sequel.function(:sum, date_mix).as(:sum))
          .to_h { |row| [row[:source_id], "#{row[:rows]}:#{row[:sum].to_i}"] }
      end

      def date_rows(dataset) = dataset.where(Sequel[:document_axes][:passage_seq_from] => nil)

      # dates_checksums' per-row mix, verbatim.
      def date_mix
        modulus = 1_000_000_007
        axes = "document_axes"
        Sequel.lit("((#{axes}.document_id % #{modulus}) * 7919 + " \
                   "(coalesce(#{axes}.not_before, 0) + 4000) * 31 + " \
                   "(coalesce(#{axes}.not_after, 0) + 4000) * 131 + " \
                   "length(coalesce(#{axes}.date_class, '')) * 7 + " \
                   "length(coalesce(#{axes}.axis_source, '')) * 3) % #{modulus}")
      end

      # source_stamps with the dates parts given.
      def source_stamps_with(catalog, dates)
        replays = {}
        replays = catalog[:derivation_stamps].to_hash(:slug, :stamped_at) if catalog.table_exists?(:derivation_stamps)
        counts = if catalog.table_exists?(:source_aggregates)
                   catalog[:source_aggregates].to_hash(:source_id, %i[documents_count passages_count])
                 else
                   {}
                 end
        catalog[:sources].select(:id, :slug).to_h do |row|
          held = Array(counts[row[:id]]).join("|")
          ["source:#{row[:id]}", "#{held}|#{moment(replays[row[:slug]])}|#{dates[row[:id]]}"]
        end
      end

      private_class_method :stored_dates, :dates_checksums_of, :date_rows, :date_mix, :source_stamps_with
    end
  end
end
