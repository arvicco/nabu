# frozen_string_literal: true

# A rebuild run's progress, beside its row (Store::RebuildRuns). A full
# rebuild ends with stages that need the built library and nothing else
# (the builders after the index, the lemma-shelf projection, the planner
# statistics, the verification, the backup); a failure there used to
# leave only "never completed", and the only way on was the whole
# drop-first run again. Three plain columns:
#
# - +done_stages+: the stages that returned, in order (a JSON list) — what
#   `nabu rebuild --resume` skips;
# - +replay_runs+: the ledger `runs` ids of the run's per-source replays
#   (a JSON list), so a resumed run closes the rows its first process
#   left failed;
# - +verdict+: the verification stage's one-line result.
#
# Rows written before this migration hold NULL in all three: nothing is
# claimed for them, and a resume refuses them.
Sequel.migration do
  change do
    alter_table(:rebuild_runs) do
      add_column :done_stages, String, text: true
      add_column :replay_runs, String, text: true
      add_column :verdict, String, text: true
    end
  end
end
