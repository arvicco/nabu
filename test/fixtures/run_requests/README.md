# run_requests — the older run records, one of each shape

The input of `bin/nabu requests migrate` in the public suite
(`test/ops/run_request_migration_test.rb`): the library's OWN record formats
before format 3, not an upstream's — so these are written to the shapes the
older gateway wrote (its `YAML.dump`, quoted times), not trimmed from a source.

- `run_approvals/20261201-load-alpha.yml` — format 1: an approval written
  before requests existed (no `format`, no `number`, no `origin`); its one run
  ended finished, exit 0.
- `run_approvals/20261202-load-beta.yml` — format 2: the loop's numbered
  request, never answered.
- `runs/20261201T100100Z-load-alpha-queued.json` — the run card alpha's run
  names (its exit status and result line decide the outcome).

The real records of the owner's box (sixteen, cut 2026-12-23) are a restricted
fixture under `local/fixtures/run-requests-2026-12-23/`, never here.
