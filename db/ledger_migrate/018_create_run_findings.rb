# frozen_string_literal: true

# What one sync found, document by document, beside its runs row. The
# counts on the row survived a sync; the NAMES did not — which files
# quarantined and why, which documents were withdrawn, which stage was
# held or deferred — they went to the terminal and were lost. One row per
# finding: +kind+ (quarantined | withdrawn | collided | held | deferred),
# +subject+ (the file reference, the document urn, the stage's name) and
# +detail+ (the error message or the reason, truncated). Bounded per run
# and kind (Store::RunFindings::CAP); the rest is one tally row of the
# kind with +subject+ NULL and +omitted+ the number left out, so a reader
# prints "… and N more" honestly. Operational history, so it lives in the
# ledger, which no rebuild drops; keyed by the run row's id.
Sequel.migration do
  change do
    create_table(:run_findings) do
      primary_key :id
      Integer :run_id, null: false
      String :kind, null: false
      String :subject, text: true
      String :detail, text: true
      Integer :omitted, null: false, default: 0

      index %i[run_id kind]
    end
  end
end
