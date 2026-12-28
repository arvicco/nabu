# frozen_string_literal: true

# Where each source's passages sit in the passage-id space — the rowid of
# the full-text index (architecture §5, "Index tiers"): what the search
# lanes read to keep a question inside one index tier by rowid ranges,
# never by reading the other tier's postings.
#
# tier_runs — one row per run: a stretch of passage ids [lo, hi] that
# holds passages of one source and of no other (gaps inside a run hold no
# passage at all). Ordered by lo, the runs tile every passage id up to the
# build's high-water mark. The tier is NOT stored: a reader looks each
# run's slug up in the source registry, so a source moved between tiers
# needs no rebuild of this table.
#
# tier_runs_stamps — what the build covered: the high-water mark (the
# highest passage id read; ids are never reused, so a run stays true for
# as long as the catalogue lives), the builder's code, and when.
#
# Derived: re-derived by its builder (Store::TierRuns) in both rebuild
# flavours, the builder refresh and `rake builders:tier_runs`; empty tables
# are the honest "not built", and the lanes then say they read both tiers.
Sequel.migration do
  up do
    create_table(:tier_runs) do
      Integer :lo, primary_key: true
      Integer :hi, null: false
      Integer :source_id, null: false
      String :slug, null: false
      Integer :passages, null: false
    end

    create_table(:tier_runs_stamps) do
      String :key, primary_key: true
      String :value, null: false
    end
  end

  down do
    drop_table(:tier_runs_stamps)
    drop_table(:tier_runs)
  end
end
