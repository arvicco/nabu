# frozen_string_literal: true

# The documents a load WROTE, beside the documents it read. A load stage
# row carries +rows+ = every document the load read (added + updated +
# skipped: the source's held documents); its time does not follow that
# count alone — an unchanged document costs a compare, an added or
# revised one its passages written and indexed (the Oracc loads of
# 2026-12: 17,727 added in 166 s, 38,193 in 323 s over about 140,000
# read). +written+ = added + updated, stamped by every sync's load from
# now on; the price of a load is fitted over both counts (Ops::LoadCost).
#
# Backfill: a sync's load row and its run row are stamped within seconds
# of each other (StageTimings at the end of the load, the runs row's
# loaded_at at record_load), so each sync load row takes added + updated
# from the run row of its source whose loaded_at lies within two minutes
# of its finished_at. Rows with no such run stay NULL (nothing honest to
# claim). A plain ADD COLUMN.
Sequel.migration do
  up do
    alter_table(:stage_timings) do
      add_column :written, Integer, null: true
    end
    window = 120
    loads = from(:stage_timings).where(kind: "sync", stage: "load").select(:id, :scope, :finished_at).all
    loads.each do |row|
      at = row[:finished_at]
      at = Time.parse(at.to_s) unless at.is_a?(Time)
      run = from(:runs).where(source_slug: row[:scope], kind: "sync").exclude(loaded_at: nil)
                       .where { (loaded_at >= at - window) & (loaded_at <= at + window) }
                       .select(:added, :updated).first
      next unless run

      from(:stage_timings).where(id: row[:id]).update(written: run[:added].to_i + run[:updated].to_i)
    end
  end

  down do
    alter_table(:stage_timings) do
      drop_column :written
    end
  end
end
