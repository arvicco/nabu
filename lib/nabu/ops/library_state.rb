# frozen_string_literal: true

require "date"
require "digest"
require "time"

module Nabu
  module Ops
    # The citable library state: one short identifier naming what the
    # catalog's documents and passages were derived from, so a citation can
    # say WHICH library it quotes (identifiers are withdrawn and texts
    # revised between syncs; a urn alone does not pin the text).
    #
    # The id is a sha256 (first 16 hex digits) over one line per catalog
    # source, in slug order:
    #
    #   slug · licence class · last ingest identity · derivation stamp
    #   fingerprint · every content-changing sync since that stamp
    #
    # - the ingest identity (sources.last_ingest_identity) names the
    #   canonical tree the source's rows were last loaded from — written by
    #   every sync and rebuild replay;
    # - the derivation stamp fingerprint names tree + parser code + fold
    #   rules + schema at the last rebuild that replayed the source;
    # - a sync does not stamp (it skips the corpus builders), so the syncs
    #   that changed content after the stamp (ledger runs of kind sync,
    #   succeeded, added + updated + withdrawn > 0, finished after the
    #   stamp) are listed with their finish time and counts — a parse-only
    #   re-parse under new code moves the id exactly when it moved rows.
    #
    # Cost: the sources and derivation_stamps tables (one row per source)
    # and the ledger's runs — never a scan of documents or passages, so it
    # is computed at the end of every rebuild and after every sync, and live
    # wherever a state is shown. Two rebuilds of identical inputs yield the
    # same id. Deliberate limits: corpus-wide builder output (facets, axes,
    # links, the fulltext index) is not part of the id — the state names the
    # text a urn resolves to, which is what a citation quotes.
    #
    # Recorded in the ledger's library_states table (ledger migration 016)
    # only when it changes, so a row's recorded_at is the date the state was
    # first seen. Public surfaces print that DATE only, never a time of day.
    module LibraryState
      SEPARATOR = "\x1f"
      ID_LENGTH = 16

      # The live state: +id+, the date it was first recorded (nil when the
      # ledger has no row for it yet), and the trigger that recorded it.
      State = Data.define(:id, :since, :trigger) do
        def label = since ? "#{id} (#{since.iso8601})" : "#{id} (not yet recorded)"
      end

      module_function

      # The state id of +catalog+ (a Sequel db) with +ledger+ (nil = no
      # sync history: the run component is empty).
      def compute(catalog:, ledger:)
        stamps = stamp_rows(catalog)
        runs = content_runs(ledger)
        lines = catalog[:sources].order(:slug).select(:slug, :license_class, :last_ingest_identity).map do |row|
          source_line(row, stamps[row[:slug]], runs.fetch(row[:slug], []))
        end
        Digest::SHA256.hexdigest(lines.join("\n"))[0, ID_LENGTH]
      end

      # The live state with its first-seen date; nil without a catalog.
      def current(catalog:, ledger:)
        return nil if catalog.nil?

        id = compute(catalog: catalog, ledger: ledger)
        row = states?(ledger) ? ledger[:library_states].where(state_id: id).order(:id).last : nil
        State.new(id: id, since: row && to_date(row[:recorded_at]), trigger: row && row[:trigger])
      end

      # Compute and record: a row only when the id differs from the latest
      # recorded one. Returns the State (nil on a pre-016 ledger, which
      # records nothing).
      def record!(catalog:, ledger:, trigger:, at: Time.now)
        return nil unless states?(ledger)

        id = compute(catalog: catalog, ledger: ledger)
        latest = ledger[:library_states].order(:id).last
        unless latest && latest[:state_id] == id
          ledger[:library_states].insert(state_id: id, recorded_at: at.utc.iso8601, trigger: trigger)
          latest = ledger[:library_states].order(:id).last
        end
        State.new(id: id, since: to_date(latest[:recorded_at]), trigger: latest[:trigger])
      end

      def source_line(row, stamp, runs)
        stamp_part = stamp ? stamp[:fingerprint] : "unstamped"
        stamped_at = stamp && to_time(stamp[:stamped_at])
        changes = runs.select { |run| stamped_at.nil? || to_time(run[:finished_at]) > stamped_at }
                      .map { |run| run_token(run) }
        [row[:slug], row[:license_class], row[:last_ingest_identity].to_s, stamp_part, *changes].join(SEPARATOR)
      end

      def run_token(run)
        "#{to_time(run[:finished_at]).utc.iso8601}:+#{run[:added]}~#{run[:updated]}-#{run[:withdrawn_count]}"
      end

      def stamp_rows(catalog)
        return {} unless catalog.table_exists?(:derivation_stamps)

        catalog[:derivation_stamps].select(:slug, :fingerprint, :stamped_at).to_hash(:slug)
      end

      # { slug => [run rows] } — content-changing, succeeded sync runs, in
      # finish order.
      def content_runs(ledger)
        return {} if ledger.nil? || !ledger.table_exists?(:runs)

        ledger[:runs].where(kind: "sync", status: "succeeded").exclude(finished_at: nil)
                     .exclude((Sequel[:added] + Sequel[:updated] + Sequel[:withdrawn_count]) => 0)
                     .order(:finished_at, :id)
                     .select(:source_slug, :finished_at, :added, :updated, :withdrawn_count)
                     .all.group_by { |run| run[:source_slug] }
      end

      def states?(ledger) = !ledger.nil? && ledger.table_exists?(:library_states)

      def to_time(value)
        case value
        when Time then value
        when DateTime then value.to_time
        else Time.parse(value.to_s)
        end
      end

      def to_date(value) = to_time(value).utc.to_date
    end
  end
end
