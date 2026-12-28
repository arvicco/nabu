# frozen_string_literal: true

module Nabu
  module Query
    # The per-row reads of the status table (Nabu::StatusReport), made
    # once for the whole table: every source row, every stats row, the
    # dictionary census per source, the dictionaries per source, and the
    # latest run and latest successful run of every slug. A field left
    # nil was not read here (its table is absent); the report then reads
    # that row its own way, as it always did.
    StatusBatch = Data.define(:sources, :stats, :dictionary_entries, :dictionaries, :latest_runs,
                              :latest_ok_runs)

    class StatusBatch
      # The statuses a run counts as a contact with upstream
      # (StatusReport's last_contact_age and synced_since?).
      # const: the run-status vocabulary, not a census
      OK_STATUSES = %w[succeeded ok].freeze

      def self.read(db:, ledger:)
        runs = ledger&.table_exists?(:runs)
        new(
          sources: Store::Source.all.to_h { |source| [source.slug, source] },
          stats: (db[:source_stats].all.to_h { |row| [row[:source_id], row] } if Store::SourceStats.available?(db)),
          dictionary_entries: (Store::DictionaryStats.entries_by_source(db) if db.table_exists?(:dictionary_stats)),
          dictionaries: (Store::Dictionary.group_and_count(:source_id).as_hash(:source_id, :count) if
                           db.table_exists?(:dictionaries)),
          latest_runs: (latest(Store::Run.dataset) if runs),
          latest_ok_runs: (latest(Store::Run.where(status: OK_STATUSES)) if runs)
        )
      end

      # { slug => the run of highest id } over +runs+, one read.
      def self.latest(runs)
        newest = runs.unordered.group(:source_slug).select { max(:id) }
        Store::Run.where(id: newest).all.to_h { |run| [run.source_slug, run] }
      end

      # The stats row of +source_id+ (SourceStats.fetch's zeros when the
      # source holds no row).
      def stats_row(source_id)
        stats[source_id] ||
          { source_id: source_id, live_documents: 0, live_passages: 0,
            withdrawn_documents: 0, retired_documents: 0, license_overrides_json: "{}" }
      end
    end
  end
end
