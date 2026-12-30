# frozen_string_literal: true

require "json"
require_relative "../store/run_findings"

module Nabu
  module Ops
    # Name again what a rebuild replay quarantined, for a replay recorded
    # before replays kept their findings (Store::RunRecorder). The names
    # are still held in the catalogue that rebuild built: the loader
    # journals every quarantine (provenance event "quarantined", the
    # document urn and its error in params), and a rebuild replays one
    # source at a time with one writer, so the journal rows stamped
    # between a replay row's start and its load are that source's.
    #
    # Exact or nothing: a row is written only when the journal holds as
    # many quarantines in its window as the row counts (an older rebuild,
    # whose catalogue is gone, finds none and is left alone). Only
    # succeeded replay rows with a count and no findings are read; the
    # catalogue is only read; the ledger is written through
    # Store::RunFindings.record! alone.
    class ReplayFindings
      EVENT = "quarantined"
      KIND = "rebuild"

      # +recorded+: [slug, names] per row written (or, on a dry run, that
      # would be); +skipped+: [slug, counted, journaled] per row whose
      # window does not hold its count.
      Report = Data.define(:recorded, :skipped)

      def initialize(ledger:, catalog:)
        @ledger = ledger
        @catalog = catalog
      end

      def backfill!(dry_run: false)
        recorded = []
        skipped = []
        candidates.each do |row|
          names = journaled(row)
          if names.size == row[:errored].to_i
            Store::RunFindings.record!(@ledger, run_id: row[:id], findings: list(names)) unless dry_run
            recorded << [row[:source_slug], names.size]
          else
            skipped << [row[:source_slug], row[:errored].to_i, names.size]
          end
        end
        Report.new(recorded: recorded, skipped: skipped)
      end

      private

      def candidates
        held = @ledger[Store::RunFindings::TABLE].select(:run_id)
        # errored is a count, never negative: not 0 is a positive count.
        @ledger[:runs].where(kind: KIND, status: "succeeded").exclude(errored: 0).exclude(loaded_at: nil)
                      .exclude(id: held).order(:id).all
      end

      # [urn, error] per journaled quarantine inside the row's window.
      def journaled(row)
        from = row[:started_at]
        to = row[:loaded_at]
        quarantines.select { |at, _| at.between?(from, to) }.map(&:last)
      end

      # Every journaled quarantine, read once ([at, [urn, error]], in
      # journal order): the journal has no index on its event, and the
      # quarantines are few (579 on the library of 2026-12-30).
      def quarantines
        @quarantines ||= @catalog[:provenance].where(event: EVENT).order(:at, :id).select(:at, :params_json)
                                              .map { |entry| [entry[:at], names(entry[:params_json])] }
      end

      def names(json)
        params = JSON.parse(json.to_s)
        [params["ref_id"], params["error"]]
      rescue JSON::ParserError
        [nil, nil]
      end

      def list(names)
        collector = Store::RunFindings::Collector.new
        names.each { |urn, error| collector.add(EVENT, urn, error) }
        collector.list
      end
    end
  end
end
