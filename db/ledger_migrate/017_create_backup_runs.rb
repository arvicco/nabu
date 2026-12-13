# frozen_string_literal: true

# One row per backup run (Store::BackupRuns). Nothing recorded that a
# backup had ever run: the job's log was empty, the ledger held only sync
# and rebuild rows, and no check could tell a working nightly copy from
# one that stopped months ago. A run now opens its row FIRST (kind, target,
# the generation it writes, its pid) and closes it with what it carried —
# the sections and the instance homes with their sizes — and whether the
# copy was VERIFIED against the live tree. +kind+ names the copy: "volume"
# (`nabu backup`, the nightly generation on the backup volume) or
# "transfer" (a whole-library export on the transport drive, the copy
# the second box receives). +status+: running | succeeded | failed |
# refused (a guard stopped it before any copy). The instants are ISO-8601
# UTC strings (the rebuild_runs precedent). Operational history, so it
# lives in the ledger, which no rebuild drops.
Sequel.migration do
  change do
    create_table(:backup_runs) do
      primary_key :id
      String :kind, null: false
      String :target, null: false
      String :generation
      String :started_at, null: false
      String :finished_at
      String :status, null: false, default: "running"
      TrueClass :verified, null: false, default: false
      Integer :files
      Integer :bytes
      String :sections, text: true
      String :homes, text: true
      Integer :pid
      String :notes, text: true

      index %i[kind started_at]
    end
  end
end
