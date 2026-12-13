# frozen_string_literal: true

# A citable library state, and the retrieval date of each upstream pin.
#
# library_states: one row each time the library's state identifier
# (Store::LibraryState — a digest over per-source ingest identities,
# derivation stamps and content-changing sync runs, never a passage scan)
# CHANGES, written at the end of every rebuild and after every sync. A
# recompute that yields the latest row's id again writes nothing, so a
# row's recorded_at is the date that state was first seen — the date a
# citation carries beside the id. +trigger+ names what recorded it
# ("rebuild", "sync <slug>").
#
# pins.fetched_at: when the pinned upstream revision was retrieved, set by
# every sync that fetched (a parse-only sync fetches nothing and leaves it
# alone). Pre-016 pins stay NULL: no honest retrieval date exists for them
# until their next fetch; readers fall back to the last sync's date and
# say so.
#
# Both timestamps are ISO 8601 strings in UTC (the rebuild_runs posture):
# a DateTime column round-trips through SQLite without its offset, and a
# date read back in another zone would cite the wrong day.
Sequel.migration do
  change do
    create_table(:library_states) do
      primary_key :id
      String :state_id, null: false
      String :recorded_at, null: false # ISO 8601, UTC
      String :trigger

      index :state_id
    end

    alter_table(:pins) do
      add_column :fetched_at, String, null: true # ISO 8601, UTC
    end
  end
end
