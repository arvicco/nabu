# Operating Nabu — the maintenance cadence

This is the runbook for keeping a Nabu install healthy over years of intermittent
attention. It wires the cadence in `docs/maintenance-and-extension.md` §1 to
concrete launchd jobs and tells you how to install them, read their output, and
react when one goes red.

The design premise (maintenance §1): *pick it back up after three months and
nothing has rotted.* The jobs below are the tripwires that make that true.

Everything here assumes a working checkout: `bundle install` has run, `bin/nabu
version` prints a version, and at least one `nabu sync` (or `nabu rebuild`) has
built `db/`.

---

## 1. The cadence at a glance

| Frequency | Command | What it guards against | Job |
|---|---|---|---|
| Nightly | `nabu backup` | local disk loss — the attic protects against *upstream* deletion, not a dead SSD (§9) | `com.nabu.backup-nightly` |
| Nightly | `nabu verify` | bitrot / tamper — canonical files silently changing under the catalog | `com.nabu.verify-nightly` |
| Weekly | `nabu sync --all` → `nabu health` → `nabu health --remote` | upstream drift, quarantine spikes, dead/moved/relicensed upstreams | `com.nabu.weekly-maintenance` |
| Monthly *(optional)* | `rake fixtures:check` | upstream **format** drift the fixtures no longer match | `com.nabu.fixtures-monthly` |
| Quarterly / Yearly | manual review (runs anomalies, gem/RuboCop updates, license re-verify) | rot the automation can't see | — (by hand) |

What each command does and its exit contract:

- **`nabu verify`** — re-parses every canonical file and compares content hashes
  against the catalog. Read-only, no network. **Exit 0** clean; **exit 1** on any
  mismatch / missing / unparseable document, with the offending URNs listed.
- **`nabu enable <axis|source…>` / `nabu disable <…>`** — the local enablement
  config (`local/config/profile.yml`). `enable` adds axes/sources to the set
  active on this box; that set governs BOTH what `sync` acquires AND the default
  row set of `list` / `status` / `health` and the MCP `nabu_status` sources
  array. Enabling a grant-gated (`availability: blocked`) source by slug runs
  its grant terms once; enabling an axis never drags a blocked member in. An
  absent config on a box that already built a library **migrates once** (every
  synced source is written out, announced) — no visibility is silently lost.
  Bare `nabu enable` (no names) shows the enabled set and writes nothing. The
  old `nabu focus …` alias was removed in 1.10.0; it now fails with a message
  naming the enable/disable command that replaces each of its verbs.
- **`nabu sync <source>`** — refuses a source not enabled on this box, printing
  the `nabu enable` on-ramp; `--parse-only` (repair/rebuild, no acquisition) is
  exempt.
- **`nabu sync --all`** — fetches and loads the **enabled** live sources only,
  naming the scope in its summary line. Network + writes `canonical/` and `db/`.
  The >20% withdrawal circuit-breaker aborts (exit 1) any source whose sync
  would gut it. One source's failure does not stop the others.
- **`nabu health`** — local, no network. Run-history trends (quarantine spikes,
  added-count collapse, withdrawal/retirement creep, stale sources), the
  mechanical postcondition invariants (§11: failed/partial last runs,
  synced-vs-populated, flag-vs-artifact, quarantine creep, pending
  migrations), plus a live golden-query replay. **Exit 1** on a loud finding
  (spike, >15% creep, a lost golden query, a failed last run, a broken
  flag-vs-artifact promise); soft warnings (collapse, 5–15% creep, stale,
  pending migrations) stay **exit 0**. The default view prints FINDINGS
  ONLY: ok rows and by-design notes (feature modules' no-rows note, empty
  owner shelves) fold into one rollup line; `--all` restores the full
  board. Collapse and stale judge only the live-cadence population (wired,
  `sync_policy: auto`, kind `source`) — frozen/manual upstreams, shelves,
  and modules read 0-added as healthy; collapse also waits until the
  trailing 0-added streak spans a day of wall clock (same-session
  re-syncs never arm it). Dangling place refs verified
  against live Pleiades are recorded in `config/place_ref_errata.yml` and
  report as one info rollup; unreviewed ones stay loud. One summary line,
  with elapsed.
- **`nabu health --remote`** — no-clone upstream probe. The strategy is keyed
  per source off the adapter: **git** sources use `git ls-remote` (liveness,
  HEAD-vs-`last_sync_sha` drift, best-effort license-drift via
  raw.githubusercontent); **HTTP-zip** sources (~40 adapters — ORACC the
  archetype) HEAD each project zip
  (200 = reachable; `Last-Modified` vs the stored `.zip-fetch.json` pin =
  drift) and GET each project `metadata.json` for license-drift — through the
  same vendored-cert path ZipFetch fetches on. A never-synced project reads
  *never-synced*, not gone. **Exit 1** iff any upstream is *gone*;
  *moved*/*behind*/*license changed* are reported but stay exit 0. (ORACC's
  standalone `metadata.json` currently serves an empty body over HTTP, so its
  license row reads *unchecked* until upstream serves it — the drift check via
  the zip `Last-Modified` is unaffected.) Drift vocabulary: *current* /
  *behind* / *unpinned* (synced before the pins ledger existed — see backfill
  below) / *never-synced* (genuinely untouched: no pin, no run, no canonical
  tree) / *frozen* (a frozen-policy source — no drift is expected, matching
  `status`'s `up=frozen`). Every `--remote` run also **persists** each source's
  verdict into the history ledger (the `source_probes` cache, one row per
  source, survives `nabu rebuild`), which is what feeds the `up=` column in
  `nabu status` (below) — so between probe runs you can still see, offline,
  whether an upstream had moved.

  **`license_watch`:** a source with `license_watch: <url>` in
  `config/sources/` has its license checked against THAT url instead of
  the strategy default — the escape hatch for upstreams whose terms live in
  a README or a repository record page (kielipankki `README.txt`, clarin.si
  records, the PROIEL-family repo READMEs) that the github-only LICENSE
  fetch and the ORACC `metadata.json` GET can't see. The probe GETs the url
  (any host, same vendored-cert client, no redirect following),
  sha256-hashes the body, and compares against a baseline on a ledger pin
  keyed by the watched url: first sight records it (*baseline recorded*), a
  match reads *license: ok*, a mismatch reads *license: CHANGED* naming the
  url. A fetch failure reads unchecked (silent per the 2026-07-13 rule), never an
  error. Candidate urls for the currently-unwatchable sources sit as
  comments in `sources.yml`; flipping one on is an OWNER decision (verify
  the url serves the terms directly first). Non-configured sources are
  untouched.
- **`nabu health --backfill-pins`** — one-shot pin recovery, **no network**.
  Sources fetched before the pins ledger existed have a canonical clone
  but no ledger pin, so drift reads *unpinned*. This records the pin from what
  is already on disk: for a git source, `git -C canonical/<slug> rev-parse
  HEAD`; for a non-git ZipFetch/FileFetch source, the `sha256` in its
  `.zip-fetch.json` / `.file-fetch.json` state file. **Read-only** on
  `canonical/`; writes **only** the ledger pins; **idempotent** (a source that
  already carries a pin is skipped). After a backfill, those sources read
  *current* / *behind* against a real pin instead of *unpinned* — or you can
  just let the next `nabu sync` record the pin.
- **`nabu status`** — per-source row: on/off, sync policy, an **`up=` upstream
  column**, live doc/passage (or dictionary-entry) counts, and the last
  run. The `up=` column is read from the probe cache, never a live network call:
  - `up=ok(2d)` — current as of a probe 2 days ago (quiet; the age is always shown);
  - `up=BEHIND(2d)` — upstream moved past our sync pin (**loud** — a sync is due);
  - `up=stale(30d)` — the last probe is older than two weeks, so even its "ok" is
    too old to trust; re-probe before deciding;
  - `up=?(unprobed)` — never probed here (run `nabu status --remote`);
  - `up=?(re-probe)` — the last probe errored; probe again before trusting it;
  - `up=?(3d)` — probed, but drift is indeterminate (unpinned / never synced /
    upstream unreachable / multi-repo with no pins yet); an *unpinned* source
    clears once `nabu health --backfill-pins` or the next sync records its pin
    (`nabu health --accept-creep SLUG [--note …]` records an owner acceptance
    of a standing quarantine level; `--all` sweeps);
  - `up=frozen` — a frozen-policy dead-project snapshot; no probe is expected;
  - `up=module` / `up=local` — feature modules and the local shelves: no
    upstream drift question exists for them.
- **`nabu status --remote`** — the **one-command informed-update flow**: run the
  live upstream probe inline (the same code path as `health --remote`, so it also
  persists the cache), then render the freshly refreshed `up=` column. Use this
  when you want an on-demand "has anything upstream actually changed?" before
  deciding to sync. MCP `nabu_status` surfaces the same cached verdict per source
  (an `upstream` object) but **never probes live** — it is a bounded status read.
- **`rake fixtures:check`** — re-fetches the small fixture samples, diffs them,
  re-runs the affected adapter tests. Never overwrites. Nonzero on drift.
- **`nabu backup`** — file-level rsync of the permanent set — canonical/
  (attic included), config/, local/ (shelves, instance config, the history
  ledger), and `.docs/` (owner ruling 2026-08-11) — to a mounted external volume. **Nothing
  under db/ ever ships**: `nabu rebuild` re-derives it (the backup
  contract, §9). The semantic vectors, which no rebuild makes, live in
  local/ (`local/vectors.sqlite3`) and ride the local/ section; a box
  still holding the old `db/vectors.sqlite3` has it moved home first (a
  rename), and while a process holds that file the backup refuses.
  Read-only on canonical/. Each run writes a hard-linked GENERATION,
  verifies it against the live tree and records itself in the ledger;
  `nabu backup --status` reads the record. **Exit 1** if the target volume is
  not mounted (the mount-point guard, §9), the volume lacks room, any rsync
  section fails, the copy does not verify, or the
  ledger still sits at the pre-2026-08-11 db/ home (run `nabu migrate-local`). Full
  detail — the external-volume workflow, the guard, restore, the drill — is §9;
  moving the library to another machine on a carried drive is §9b.

### What `nabu sync <source>` actually does

One sync is four steps, in order, each honest about what it touched —
and since 2026-08-19 every long stage NARRATES: the run opens with
`<slug>: last sync took 5m48s` (from the ledger's runs history), each
multi-second stage announces with the estimate its last run earned
(`~6m (last run 5m48s over 1,234,567 rows)`, scaled when the row count
drifted), a stage with no history says `first run — no estimate`
honestly, and once ticks flow the counter projects `~3m left`. The
per-stage wall times persist in the ledger's `stage_timings` table
(append-only; the latest row governs), so estimates appear from each
source's **second** sync — the price of never guessing:

1. **Fetch canonical.** The adapter brings the upstream snapshot into
   `canonical/<slug>/` non-destructively: git fetches go through the
   attic discipline (files upstream scrapped are copied to `.attic/`
   before the merge, never lost), the >20% mass-deletion breaker can
   abort the whole sync before anything changes, and the fetched sha is
   pinned in the history ledger. `--parse-only` skips this step.
2. **Parse and load the catalog.** Every discovered document is parsed
   and upserted by URN (unchanged content is skipped byte-identically; a
   malformed file is quarantined and counted, never silently dropped),
   and documents that vanished upstream are marked withdrawn — never
   hard-deleted.
3. **Derived layers.** Whatever the source's grain mints rides in with
   the load — dictionary entries and reflex edges, language-dossier
   records, owner notes — and a reference-bearing shelf re-derives its
   reference edges into the links journal. (The date/place axes and the
   facet table regenerate at `nabu rebuild`.)
4. **Index maintenance — incremental per source.** The sync
   refreshes only THIS source's slice of the fulltext index: its rows
   are deleted from the search/lemma/trigram tables and re-inserted from
   the catalog (so a document withdrawn upstream leaves the index here),
   the alignment index rebuilds only if the source is a registered
   alignment witness, and the cognate closure only if the source's
   lemmas or reflex edges changed. Index-inert shelves — notes, language
   dossiers, source dossiers — skip this step entirely, which is why a
   `sync local-notes` is instant. The result is row-identical to a full
   re-index (test-pinned); `nabu rebuild` remains the from-scratch
   full-reindex path.

One example line, annotated:

```
corph                    2f4a9c1b8e07  +0 added  ~3 updated  =1281 skipped  -1 withdrawn  !0 errored  indexed 17942 passages (corph)
```

fetched commit `2f4a9c1b`; 3 documents changed upstream, 1,281 were
byte-identical, 1 vanished (withdrawn, not deleted), none quarantined;
the index now carries corph's 17,942 live passages — the count is the
source's own, not the corpus total, because nothing else was reindexed.
An index-inert shelf prints no `indexed` fragment at all.

A `kind: module` row holds no documents by invariant, so its line drops
the document counters and reports what moved instead — the ref, the
changed files, and the seam census with its delta where the module's
seam has one (nabu-lects today):

```
nabu-lects               1a2b3c4d5e6f..9f8e7d6c5b4a  2 files changed: CHANGELOG.md, lects.yml  248 anchors (+2) · 125 stages · 27 varieties · 157 codemap rows
nabu-places              unchanged at 0d1e2f3a4b5c
```

A census-less module shows its changed-file list alone. The same census
(or, census-less, the pin `module @ <sha>`) replaces "empty" on the
module's `nabu list` row and card, and fills the `holds:` line of
`nabu status <module>` and its `status --long` cell.


Flags worth knowing beyond `--parse-only`: `--redownload` wipes the
source's canonical tree first (a deliberate refetch-from-zero),
`--grant-acknowledged` records a grant acknowledgment non-interactively
(scripted syncs of grant-gated sources), and `--force` overrides the
mass-deletion breaker — after you have READ what it would withdraw.

Since 2026-08-19 a zip source survives hostile member names: when `unzip`
dies on a member whose filename bytes the filesystem cannot hold (a
live case: a CP949-named stray in an upstream dump), the fetch falls
back to the in-process zip reader, lands every extractable member
CRC-verified, and reports the skipped names loudly — a junk-named
member is a note, not a failed sync.

### What is NOT automated (on purpose)

Per `CLAUDE.md`, **real syncs stay eyeball-verified events.** The weekly
`sync --all` job exists for you to enable *deliberately* once you're comfortable
letting it run unattended — it is not on by default. The circuit-breaker is a
guard, not a substitute for occasionally watching a run and spot-checking a few
passages (`nabu status`, `nabu show`). If in doubt, leave the weekly job
uninstalled and run `nabu sync --all` by hand.

The nightly `verify` job is safe to run unattended without reservation — it only
reads.

---

### The registry vocabulary — kinds and flags (who syncs, when, and why)

Every row in `config/sources/` is one of three **kinds**, and four
orthogonal switches govern what happens to it. These answer different
questions and never substitute for each other (owner semantics ruling
2026-08-18, reaffirming the 2026-07-24 nomenclature ruling).

| Kind | What it is | Catalog rows | Examples |
|---|---|---|---|
| `source` (default) | a text corpus — an adapter that fetches, parses, and mints documents/passages | yes | perseus-greek, cdli, osta, achemenet |
| `shelf` | an owner-memory shelf — local fetch (`LocalFetch`), no network, no `sync_policy` (kind implies it) | yes (local grains) | local-library, local-notes |
| `module` | an instrument — canonical data that feeds derived features (links crosswalks, gazetteers, sign spines, fold tables), minting **zero** catalog rows | no | trismegistos, pleiades, osl, unikemet, burman-concordance |

| Flag | Question it answers | Who sets it |
|---|---|---|
| `wired` | **Is the sync link tested and declared working?** A verification FACT about the channel, for every kind — flipped `true` once, after the owner-verified first sync (adapter checklist §6). It says nothing about cadence or desirability. | the loop, at first-sync verification |
| enabled (`nabu enable`, `local/config/profile.yml`) | **Does THIS box work with this source?** The instance profile — `sync <slug>` refuses an un-enabled source; modules are pre-enabled by nature (they never gate on enablement). | the owner, per box |
| `sync_policy` | **What cadence?** `auto` = swept by `sync --all` (living upstreams) · `manual` = owner-fired by name (size/pacing) · `frozen` = dead upstream, synced once. Shelves have none (kind implies local). | the registry, at adoption |
| `grant_required` / `availability` | **May we, publicly?** Permission-bound sources are skipped by `--all` until the grant is acknowledged; `availability: blocked` rows never advertise on public surfaces. | owner rulings |

**The `sync --all` sweep predicate, verbatim:** `kind: source` AND
`wired` AND `sync_policy: auto` AND enabled-on-this-box AND
grant-acknowledged. Note what is NOT in that list doing double duty:
a module is excluded **by kind** (it mints no catalog rows and its
derived features re-run at rebuild), never by keeping `wired` false —
the retired "PERMANENTLY false for modules" convention conflated
channel verification with cadence and is gone. A module
whose first fetch landed is `wired: true` like any other verified
channel; you sync it by name only when its upstream versions (rare —
most instrument upstreams are frozen deposits), and its derived edges
and features re-derive at every `nabu rebuild` regardless.

Supporting per-row markers, briefly: `axes` (desk membership — every
source names its desks), `siblings` (co-minted document lanes, e.g.
osta's `-vrt`), `lemma_tier` (`silver` marks automatic lemmatization —
the GLAUx rule), `fuzzy_index` (opt-in to the documentary trigram
index), `requires` (module dependency chains, package-manager
semantics), `group: core` (and `group: signs` — `nabu sync signs` sweeps the sign-spine modules the same way) (registry-sibling instruments quickstart
sweeps via `nabu sync core`).

## 2. Why launchd needs help finding Ruby

This is the one genuinely fiddly part; get it right and the rest is mechanical.

A launchd job runs with **none of your interactive shell's setup**: no
`~/.zprofile`, no Homebrew `PATH`, no rbenv/chruby shims, no `bundle` on `PATH`.
Its `PATH` is a bare `/usr/bin:/bin:/usr/sbin:/sbin`, where `ruby` is macOS's
ancient system Ruby — the wrong interpreter. A job that just says `bundle exec
bin/nabu verify` will fail with "command not found: bundle" or load the wrong
Ruby.

The templates solve this by **naming the Ruby/bundle bindir explicitly** in the
job's environment:

```xml
<key>WorkingDirectory</key>
<string>__NABU_ROOT__</string>
<key>EnvironmentVariables</key>
<dict>
  <key>PATH</key>
  <string>__RUBY_BIN_DIR__:/usr/bin:/bin:/usr/sbin:/sbin</string>
</dict>
<key>ProgramArguments</key>
<array>
  <string>/bin/sh</string>
  <string>-c</string>
  <string>exec bundle exec bin/nabu verify</string>
</array>
```

With `__RUBY_BIN_DIR__` prepended to `PATH`:

- `bundle` resolves to your real bundler,
- `bin/nabu`'s `#!/usr/bin/env ruby` shebang finds the matching interpreter,
- `git` (which `sync` shells out to) resolves from `/usr/bin`.

And `WorkingDirectory: __NABU_ROOT__` lets Bundler find the `Gemfile` and the
adapters find `canonical/`.

### Finding your `__RUBY_BIN_DIR__`

From inside the repo, ask the same Ruby the suite uses:

```sh
cd /path/to/nabu
dirname "$(which ruby)"          # Homebrew: /opt/homebrew/bin
```

- **Homebrew** (this box): `/opt/homebrew/bin`.
- **rbenv:** point at the concrete version's bin, **not** the shim dir — shims
  need `rbenv init` which the job won't run:
  `dirname "$(rbenv which ruby)"` → e.g. `~/.rbenv/versions/3.3.5/bin`.
- **chruby / asdf:** likewise the concrete install's `bin`.

> Note on this box specifically: bare `rake` resolves to the wrong Ruby, which is
> why every command goes through `bundle exec` and the job pins the bindir. If
> you upgrade Ruby, update `__RUBY_BIN_DIR__` in the installed plists (rbenv
> version bumps move the path).

---

## 3. Installing a job

The plists in `ops/launchd/` are **templates** — nothing here is auto-installed.
Installing is: substitute the two placeholders, drop the file in
`~/Library/LaunchAgents/`, and `bootstrap` it.

Placeholders (identical across all three templates):

| Placeholder | Value |
|---|---|
| `__NABU_ROOT__` | absolute path to this checkout, e.g. `/path/to/nabu` |
| `__RUBY_BIN_DIR__` | the Ruby/bundle bindir from §2, e.g. `/opt/homebrew/bin` |

Install the nightly verify job (the safe one to start with) — run this from
inside your checkout, so the real path is written into the installed copy only:

```sh
NABU_ROOT="$(git rev-parse --show-toplevel)"
RUBY_BIN_DIR="$(cd "$NABU_ROOT" && dirname "$(which ruby)")"
LABEL="com.nabu.verify-nightly"
DEST="$HOME/Library/LaunchAgents/$LABEL.plist"

sed -e "s#__NABU_ROOT__#$NABU_ROOT#g" \
    -e "s#__RUBY_BIN_DIR__#$RUBY_BIN_DIR#g" \
    "$NABU_ROOT/ops/launchd/$LABEL.plist" > "$DEST"

# Sanity-check the substituted plist before loading it.
plutil -lint "$DEST"

# Load it into your GUI login session's domain.
launchctl bootstrap "gui/$(id -u)" "$DEST"
```

`sed` with `#` delimiters avoids clashing with the `/` in the paths. Repeat for
`com.nabu.weekly-maintenance` and (optionally) `com.nabu.fixtures-monthly` by
changing `LABEL` — but read §1's warning before enabling the weekly sync.

### Test-fire a job immediately (don't wait for the calendar)

`bootstrap` only *schedules* the job; it won't run until its
`StartCalendarInterval`. To prove it works now:

```sh
launchctl kickstart -k "gui/$(id -u)/com.nabu.verify-nightly"
```

`-k` kills any running copy first and starts a fresh one. Then read the logs
(§5). This is the acceptance test for a freshly installed job.

Inspect a loaded job:

```sh
launchctl print "gui/$(id -u)/com.nabu.verify-nightly"   # full state, last exit code
launchctl list | grep com.nabu                            # quick "is it loaded" check
```

### Uninstall

```sh
launchctl bootout "gui/$(id -u)/com.nabu.verify-nightly"
rm "$HOME/Library/LaunchAgents/com.nabu.verify-nightly.plist"
```

`bootout` unloads it from the running session; removing the file stops it
reloading at next login. Editing an installed plist requires a
`bootout` + `bootstrap` cycle to take effect (launchd caches the loaded copy).

---

## 4. Scheduling knobs

The templates ship with sensible, adjustable times:

| Job | Default schedule | Key |
|---|---|---|
| `com.nabu.backup-nightly` | daily 02:30 | `StartCalendarInterval` `Hour`/`Minute` |
| `com.nabu.verify-nightly` | daily 03:15 | `StartCalendarInterval` `Hour`/`Minute` |
| `com.nabu.weekly-maintenance` | Sundays 04:00 | `Weekday` `0` + `Hour`/`Minute` |
| `com.nabu.fixtures-monthly` | 1st of month 05:00 | `Day` `1` + `Hour`/`Minute` |

Notes:

- `Weekday` is `0`–`7` with both `0` and `7` meaning Sunday.
- A job missed because the Mac was **asleep or powered off** runs shortly after
  wake — launchd fires a `StartCalendarInterval` job once on the next
  opportunity, it does not queue every missed slot.
- Times are local. Keep the nightly job comfortably before the weekly one if you
  ever put both on the same day.
- `ProcessType: Background` (set in every template) tells the scheduler these are
  low-priority; they won't fight foreground work for CPU/IO.

---

## 5. Reading results

Each job redirects stdout and stderr to the repo's **gitignored** `log/` dir:

```
log/backup-nightly.out.log        log/backup-nightly.err.log
log/verify-nightly.out.log        log/verify-nightly.err.log
log/weekly-maintenance.out.log    log/weekly-maintenance.err.log
log/fixtures-monthly.out.log      log/fixtures-monthly.err.log
```

`.out.log` holds the normal report (the same text you'd see running the command
by hand); `.err.log` holds Thor's failure summary when the command exits nonzero.
launchd **appends** across runs and never rotates — truncate them yourself if
they grow (`: > log/verify-nightly.out.log`), or add a `newsyslog`/logrotate rule.

The **exit code** is the machine-readable verdict. launchd records the last
exit status; read it with:

```sh
launchctl print "gui/$(id -u)/com.nabu.verify-nightly" | grep -i 'last exit'
```

Exit-code contract recap: `verify` → 1 on any hash mismatch; `health` → 1 on a
loud finding; `health --remote` → 1 only if an upstream is gone; `sync --all` →
per-source, a tripped breaker aborts that source. The weekly job runs its three
commands regardless of each other's exit code, so scan the whole `.out.log`, not
just the tail.

---

## 6. What to do when a job goes red

Match the symptom to the failure class:

### `verify` reports a MISMATCH / MISSING / UNPARSEABLE
A canonical file changed out from under the catalog. This is the bitrot/tamper
alarm.
- **MISMATCH** — the file's content no longer hashes to what the catalog
  recorded. Suspect **disk trouble or tampering** first (canonical is the
  permanent asset; nothing but a sync should ever rewrite it). Check disk SMART
  status and your backups. If the change is *intended* (you edited canonical by
  hand — rare), reconcile by rebuilding: `nabu rebuild` re-derives `db/` from
  canonical so the hashes match again.
- **MISSING** — a canonical file the catalog expects is gone. Restore it from
  backup or the source's git history, then `nabu rebuild`.
- **UNPARSEABLE** — a file that used to parse no longer does; likely corruption.
  Same drill: restore + rebuild.
- Remember: `db/` is disposable (`nabu rebuild` regenerates it). `canonical/` is
  not — protect it. The attic protects against *upstream* deletion, **not local
  disk loss; backups remain the answer** (maintenance §7, architecture §8).

### `health` shows a loud ANOMALY (exit 1)
Read the report — it names the source and the signal.
- **last … run FAILED** — the source's most recent sync/rebuild run failed; the
  line carries the recorded error. A companion **partial load** line means the
  failed run wrote rows before dying — the catalog holds a half-loaded source.
  Same cure either way: re-run the sync (idempotent) or rebuild (§11).
- **latest run succeeded … zero documents/entries/records** — the ledger
  records a successful latest run but the catalog holds nothing for the
  source: the half-loaded-catalog signature a crashed rebuild leaves for the
  sources it never reached — or a source synced-to-nothing (the disabled-liv
  case; the check ignores `enabled` on purpose). Rebuild or re-sync.
- **quarantine spike** — a sync suddenly quarantined far more documents than its
  history. Usually an **upstream format change** broke a parser. Reproduce with
  `nabu sync <slug> --parse-only` (no network), inspect a quarantined file, fix
  the adapter/parser, re-run. Do **not** accept the run until the count returns
  to baseline.
- **quarantine delta / creep** — the errored count moved off its recorded
  baseline (announced at the sync/rebuild that moved it), or drifted
  cumulatively above its low-water mark across ok runs (§11). Triage as a
  spike; an accepted new level goes quiet on its own (the baseline advances).
- **fuzzy_index flagged but … / timeline extractor … 0 rows / reflexes … 0 rows /
  language_names census …** — flag-vs-artifact (§11): config or code promises
  a derived surface the database does not hold. The message names the fix
  (a reindex, a rebuild, or a `--parse-only` resync).
- **withdrawal/retirement creep >15%** — slow upstream bleed the per-sync 20%
  breaker never trips on. Check `nabu health --remote` and the source's upstream:
  is it shrinking legitimately, or restructuring? Consider `sync_policy: frozen`
  if the project is winding down.
- **golden query lost** — a known query stopped returning its expected passage.
  This is a loader/normalizer/indexer regression the unit tests missed. Bisect
  recent changes; `nabu rebuild` to rule out a stale index.

### `nabu status` shows `up=BEHIND` (or you want to check before syncing)
`up=BEHIND(Nd)` means the last probe found upstream had moved past our sync pin —
a sync is due, and now it's an *informed* one. If the column reads `up=?(unprobed)`
or `up=stale(Nd)`, the cache can't answer "did it change?"; run `nabu status
--remote` to probe inline and refresh the column in one command, then decide.
This is the whole point of the column: an update is a choice you can see the
reason for, not a blind weekly ritual.

### `health --remote` shows a gone / moved / license-changed upstream
- **GONE (exit 1)** — the upstream probe failed: `git ls-remote` for a git
  source, or a non-200/non-redirect HEAD on a project zip for an HTTP-zip
  source (ORACC). Check the URL/repo by hand: did the org rename, the repo
  move, or the project die? If it's dead, set `sync_policy: frozen` in
  `config/sources/` (stop hitting it; keep what you have — retained docs
  stay live and searchable). If it moved, update the `upstream_url` (git) or
  the project list / URL shape (HTTP-zip).
- **MOVED** — best-effort redirect signal; the stored URL may be stale. Update
  it when convenient.
- **license CHANGED** — the upstream LICENSE file's hash differs from the
  recorded baseline. **Review it before the next sync.** A relicense (e.g. a
  source going non-commercial or restricted) may mean you should freeze the
  source rather than keep ingesting under terms you haven't accepted. Retained
  docs keep the license they were fetched under (conventions §7); new fetches
  would land under the new one.

### `sync --all` aborted a source (circuit-breaker)
An upstream restructure looked like a mass deletion (>20% of docs). The sync
wrote **nothing** for that source (the tree is left byte-unchanged before the
breaker). Investigate the upstream diff by hand; if the deletion is real and
intended, re-run that source with `nabu sync <slug> --force`. If it's a
restructure/rename, the attic + rename detection should have handled it —
re-run without `--force` and check `nabu status` for retired counts.

### Will this change dirty the stamps? (before a pick or a merge)

The derivation fingerprint digests a fixed set of files; a change to one of
them dirties stamps, and a change to the shared core prices the next
incremental as a full replay. Two tasks answer from git and the
fingerprint's own lists in seconds — no canonical tree, no database:

```sh
bundle exec rake stamps:digest_files            # every digested file, by component
bundle exec rake "stamps:touched[<base>]"        # what changed since <base>, by component
```

`stamps:touched` reads every change since the base commit — committed on
the branch, staged, unstaged, deleted, untracked — and names the component
each digested file belongs to: shared core, migration, fold rules
(`normalize.rb`), alignment table, index core, the fingerprint's own formula
(`derivation_fingerprint.rb`, outside its own digest but able to move every
stamp through its lists), builders, fold modules (with their languages),
adapters (with the sources whose closure reads them), parser config data,
registry entries. It **exits 1** when any of the first six changed: those
move every stamp or re-derive the whole index. The others name what moves
and exit 0. It says which component moved, not which stamp: the price is
still the dry run's (`nabu rebuild --incremental --dry-run`).

### Derivation stamps read all-dirty after a fingerprint FORMULA change

`rebuild --incremental --dry-run` showing every source dirty right after
pulling a code change that only reworked how `Nabu::DerivationFingerprint`
*spells* its digests (the language-scoped fold tokens of 2026-07-22 were exactly this)
does not mean the corpus needs re-deriving — the stored stamps are just
written in the old spelling. **Owner-only** escape hatch:

```sh
rake "stamps:rebless[i-verified-current-full-rebuild]"
```

It recomputes every source's fingerprint against current code and rewrites
the stamps, deriving nothing, printing each rewrite. The attestation string
is mandatory and means what it says: this is valid **only immediately after
a verified full rebuild, on canonical that has not changed since**, under
code whose derivation semantics are unchanged. The blast radius of misuse
is the worst failure Nabu has: a blessed stamp for rows current code would
not produce means every future incremental **silently skips** that source —
under-derivation with no error anywhere, discovered only when a query
returns stale text. When in any doubt, run `nabu rebuild` instead; a wasted
full rebuild costs hours, a false blessing costs correctness.

### Derivation stamps read all-dirty after a no-op refactor (by proof)

A pure move or file fold under `lib/nabu/` re-hashes the shared derivation
core, so every stamp reads `parser` dirty although no derived row would
change. Rather than bless on your word alone, make current code prove it:

```sh
rake "stamps:rebless_by_proof[i-verified-canonical-unchanged-since-stamping]"
rake "stamps:rebless_by_proof[i-verified-canonical-unchanged-since-stamping,50]"   # larger sample
```

Per dirty source whose drift is code-only (parser/fold/config — the stamp's
canonical identity and migration level must still match), it walks the
source's discovery in full (every live catalog document must still be
discovered), then parses a deterministic stratified sample of the
discovered documents — the first, the last and evenly spaced between, 20 by
default — through current code, writing nothing, and byte-compares each
against the catalog: passage count, each passage's urn and text, then the
passage and document content shas, metadata, license override and
retirement flag. Identical ⇒ that source is reblessed (the `stamps:rebless`
write path); any divergence ⇒ the stamp is untouched and the line names the
first diverging urn and what differed. Canonical/migration drift, unstamped
or weak sources, non-passage kinds and sources with a dictionary lane are
named "not provable" and stay dirty — the incremental replays them. The run
prints a ledger estimate first (each source's last rebuild load time scaled
to the sample) and never fetches.

The proof covers **code, not data** — hence the attestation that canonical
is unchanged since the stamps were minted — and a sample is evidence, not
exhaustion: a change that alters only documents the sample misses passes.
Use it for uniform no-op refactors; for anything that targets a subset of
documents, run the incremental.

### Derivation stamps read all-dirty after a fingerprint-bookkeeping change (by code diff)

When the code that moved since the last full rebuild is the fingerprint's own
bookkeeping — a file carved out of the shared core, a list moved out of an
adapter — every stamp reads dirty though nothing a source's rows depend on
changed. The exact instrument compares code, not samples, and parses nothing:

```sh
DRY_RUN=1 bundle exec rake stamps:rebless_by_diff            # the verdict table; writes nothing
bundle exec rake stamps:rebless_by_diff                      # rewrite the proven stamps
bundle exec rake "stamps:rebless_by_diff[<commit>]"          # name the base yourself
```

The BASE is the commit the last full rebuild ran: by default the code
revision its ledger row recorded (`nabu verify` prints it as "code …"). The
base tree (lib/, db/migrate/, config/) is taken from git objects with
`git archive`, never from the working tree. A source's stamp is rewritten only
when all three hold:

1. **The stored stamp is the base's.** The base commit's own fingerprint code,
   run over the base tree and today's canonical bytes, reproduces the stored
   stamp exactly, which proves the canonical bytes, registry flags, config data,
   fold tables and schema are as they were at stamping. Canonical and migration
   drift are also checked directly first.
2. **Only the formula moved.** The running fingerprint code gives the same
   fingerprint over the base tree as over the working tree: every file it counts
   for the source is byte-identical at the base and now.
3. **The index gate.** The running formula's fulltext-index digest is the same
   over both trees. This is conservative: while index code has moved since the
   base, no source is reblessed (the index sentinel re-derives the index whole
   anyway).

Everything else stays dirty, and the source's line names why: unstamped, weak
identity, canonical or migration moved, a stamp the base did not mint, the code
components that moved (parser, fold, config), or the index gate. The written stamp is exactly
what the running code computes, the stamp an incremental would mint. The dry
run reads the identity memos and never writes them. The real run refuses while
any other library writer runs (the rebuild preflight's writer census, or a
live unfinished rebuild), holds the catalog write window for the write, and
records itself in the history ledger as a `rebuild_runs` row of mode
`stamp-diff`. No attestation is asked: the proof is mechanical, and a source
it cannot prove keeps its stamp. Cost: one canonical-identity sweep (the
incremental's own, served by its memos) plus two short probe processes over
the extracted base tree.

---

## 7. Notifications (optional, owner-configured)

**The templates only write logs. Nothing notifies you by default** — no ntfy, no
email, no webhook is wired. To get pushed a message on failure, add it yourself.

The simplest approach: wrap the command so a nonzero exit fires a webhook. For
example, to ping [ntfy.sh](https://ntfy.sh) when the nightly verify fails, change
that job's `ProgramArguments` script to:

```xml
<key>ProgramArguments</key>
<array>
  <string>/bin/sh</string>
  <string>-c</string>
  <string>bundle exec bin/nabu verify || curl -fsS -H "Title: nabu verify FAILED" -d "check log/verify-nightly.err.log" https://ntfy.sh/YOUR-PRIVATE-TOPIC</string>
</array>
```

The `|| curl …` runs only on a nonzero exit, so you hear about failures and stay
quiet on success. Any webhook works (Slack incoming webhook, a self-hosted ntfy,
`osascript -e 'display notification …'` for a local banner) — swap the `curl`.
For the weekly job, wrap the whole three-command block or notify per command;
because those run regardless of each other's exit, capture the exit codes if you
want a combined verdict.

This is left to you deliberately: notification endpoints are personal, contain
secrets (topic URLs, tokens), and don't belong in a committed template.

---

## 8. Quick reference

```sh
# Run the cadence by hand (no launchd needed):
bundle exec bin/nabu backup                                   # nightly (§9)
bundle exec bin/nabu verify                                   # nightly
bundle exec bin/nabu sync --all && \
  bundle exec bin/nabu health && \
  bundle exec bin/nabu health --remote                        # weekly
bundle exec rake fixtures:check                               # monthly (optional)
bundle exec rake ops:drill                                    # restore drill (§9)
bundle exec bin/nabu runs                                     # what runs on this box (§8c)
bundle exec bin/nabu runs roster                              # every paced crawl at a glance: one table row each (§8c)
bundle exec bin/nabu runs blocks                              # past crawl slices proven blocked, refusals still ledgered (read-only)

# Rebuild the derived db/ (§9a) — price first:
bundle exec bin/nabu rebuild --dry-run                        # full: the plan + the priced preflight
bundle exec bin/nabu rebuild --incremental --dry-run          # incremental: clean/dirty per source

# Move the library to another machine on a carried drive (§9b):
bundle exec bin/nabu reconstruct backupset --whole --export /Volumes/Drive/nabu   # sending machine
bundle exec bin/nabu reconstruct receive                      # receiving machine, fresh clone: finds the drive's export

# Install / test-fire / remove a job (repeat per label):
sed -e "s#__NABU_ROOT__#$PWD#g" \
    -e "s#__RUBY_BIN_DIR__#$(dirname "$(which ruby)")#g" \
    ops/launchd/com.nabu.verify-nightly.plist \
    > ~/Library/LaunchAgents/com.nabu.verify-nightly.plist
launchctl bootstrap "gui/$(id -u)" ~/Library/LaunchAgents/com.nabu.verify-nightly.plist
launchctl kickstart -k "gui/$(id -u)/com.nabu.verify-nightly"   # fire now
launchctl print "gui/$(id -u)/com.nabu.verify-nightly"          # inspect
launchctl bootout "gui/$(id -u)/com.nabu.verify-nightly"        # uninstall
```

### 8b. Rake task reference

Every rake task, what it does, and when to reach for it (`rake -T`
prints the live list; this table adds the *when* and the danger notes).
On this box run them as `bundle exec rake …` (§2).

| Task | What / when | Notes |
|---|---|---|
| `rake test` | Full offline suite. Before every commit; the gate. Runs as parallel worker processes (test/parallel/runner.rb: files batched, heavy files sharded by method, scheduled heaviest-first from `tmp/test-timings.json`) and prints ONE Minitest-shaped summary line; a worker that dies counts as an error and its log is printed. | Never piped — read the tail. `NABU_TEST_WORKERS=n` (default: CPU count); `NABU_TEST_SERIAL=1` or `rake test:serial` = the classic single process; `TEST=path` always single-process; `NABU_TEST_TRACE=1` per-job timings. |
| `rake lint` / `rake lint:fix` | RuboCop / with safe autocorrections. The gate's second half. | `lint:fix` applies safe cops only. |
| `rake census:check` | Era-bound literals carry `# census:`/`# const:` markers. Runs in the gate. | Miss = exit 1; recalibration doctrine (dev-loop §6b). |
| `rake fixtures:check[source]` | Re-fetch upstream samples, drift-check against checked-in fixtures. Monthly cadence (§1); never overwrites. | Network; owner-fired. |
| `rake fixtures:refresh[source]` | Re-fetch and OVERWRITE a source's fixtures — explicit adoption of upstream drift. | Network; deliberate act, review the diff. |
| `rake fold:hani[variants_path]` | Regenerate the lzh/och trad↔simp↔variant fold module from held Unihan. | Fold change dirties the CJK shelves' stamps — re-derive owner-scheduled. |
| `rake fold:jpn[mappings,kanjidic]` | Regenerate the jpn kyūjitai↔shinjitai fold (jinmeiyō + KANJIDIC2-jōyō lanes). | Same stamp caveat, jpn scope. |
| `rake gaiji:aozora_ids[census]` | Regenerate the Aozora IDS display lane from the checked-in description census. | Pure function of the census tsv; drift-pinned by test. |
| `rake fold:xct[verbs]` | Regenerate the Classical Tibetan verb-stem fold module. | Same stamp caveat, xct scope. |
| `rake site:data` | Regenerate `site/_data/` (desks + census) from the registries and the live catalog. | Run where the catalog exists. |
| `rake site:refresh` | The one gate refresh: `site:data` + `site:axes` + `site:sources`. | The standard pre-release step (§12). |
| `rake site:preview` | Serve the site locally for staged-change review (port 4747). | Read-only. |
| `rake site:axes` | Regenerate the per-axis site pages (one per registry axis — 28 as of October 2026) + index from registry, fragments, and LIVE catalog counts. | Run only where the catalog exists (main checkout) — a catalog-less run degrades holdings. |
| `rake site:check` | Drift check: source-dossier descriptions vs docs/library.md. | Exit 1 on drift; never generates. |
| `rake scenarios:run` / `rake "scenarios:run[1 7 42]"` | The task scenarios as a gate instrument (`Nabu::Ops::ScenarioRun`): each scenario's read commands run one at a time against the live library through `bin/nabu`, each with a kill at `SCENARIOS_TIMEOUT` seconds (default 120, the whole process group); the output is held against the scenario's `expect:` list (`must_include`, `must_not_include`, `matches`, `first_line_matches`, scoped by `first_hits` / `first_lines`, plus `exit`, `max_seconds`, `fails_as`) and the budgets (reader commands under 3 s, cards under 2 s, nothing over 10 s). The report opens with what does not pass, in plain words ("N of M scenario(s) do not pass; the gate stops:", then each scenario named — WRONG, CANNOT ASK, SLOW, OVER BUDGET, UNVERIFIED — with its reasons; or "every one of the M scenario(s) run passes"), then the tally (pass / wrong / missing / slow / unverified), the count of scenarios carrying a `rewritten:` note (free text: a scenario that could not be made to pass, re-written for a like task that can), each budget breach, the verdicts that moved from the ones the file records, and one row for the tooling board's tally table. A scenario without `expect:` is unverified, never pass; a writing command (`export`, a `--export`/`--save`/`--out` flag) is never run. | Run at every gate from the main checkout. The scenario file is untracked working material: `SCENARIOS_FILE` (default `.docs/surveys/tooling-scenarios-2026-12.yml`), an absent file = one skip line. `SCENARIOS_OUT` (a directory → `scenario-tally-<date>.yml`, or a file path) writes the dated tally; `SCENARIOS_GATE` names the gate in the board row. Never rewrites an expectation. A gate, like the test suite: exit 1 when any scenario of the run does not pass — wrong, cannot be asked, slow (killed, over the ceiling or over its own `max_seconds`), over budget (a right answer over the card or reader budget below the ceiling — named OVER BUDGET with the measured time and the limit, and counted as slow in the tally) or unverified — whatever verdict the file recorded before; a run restricted to ids (`[ids]` or `SCENARIOS_IDS`) exits by the same rule over the ids run. There is no exemption: a scenario that cannot be made to pass is re-written for a like one that can. `rake boards:check` flags a current phase whose number divides by three with neither a tooling packet nor a stated carries-no-tooling reason in its plan doc, and a closed gate with no tally row on `.docs/tooling/plan.md` (no `.docs/tooling/` = skip). |
| `rake plans:live` | The time budgets as structure (`Nabu::Ops::PlanLive`): every probe of `config/plan_budgets.yml` (each reader surface, its search lanes one by one) run once in-process against the live library with every SQL statement captured and its query plan read on the same connection; every full scan of a large table (100,000 rows or more, sized from the library's own files; `PLANS_THRESHOLD` overrides) is printed — FLAG when undeclared, `declared:` with its reason (and "to mend") when the budget file names it. Nothing is timed. The suite runs the same probes on the fixture library and on that library enlarged four-fold (`test/plan_budgets_test.rb`): an undeclared scan, a statement that repeats more often on the larger library (a query per row) or a plan that reaches its tables another way fails it, and so does a reader command without an entry in the budget file. | Read-only: any write a command attempts is refused before SQLite sees it (temporary tables and in-memory helpers allowed) and reported. Run at every gate's tooling review from the main checkout. Exit 1 on an undeclared finding. |
| `rake docs:verify` / `rake "docs:verify[network]"` | Run the taught command flows (both quickstarts, the README install block, the MCP recipes) in a fresh-clone sandbox; one OK/FAIL verdict line per documented claim. Plan: `config/docs_verify.yml`. | Offline by default (network steps print NET; an unroutable proxy guards the rest); `[network]` adds the real starter-shelf sync (~690 MB). Exit 1 on any FAIL. Verifies the committed HEAD. |
| `rake ops:drill` | Fresh-machine restore drill against a throwaway copy (§9). | Long; owner-fired. |
| `rake tools:embed` / `rake "tools:stanza[LANG]"` / `rake tools:hooks` / `rake tools:status` | The external tools, one idempotent task each: the semantic-search stack (venv, model, sqlite-vec), the silver-lemma stack (`LANG` defaults to `la`), the git hook pack; `tools:status` is the board of what is installed where. The ONLY install route — never a hand-run list of shell steps. | Network for `embed`/`stanza`; re-runnable. Recipes: [manual/embed-venv.md](manual/embed-venv.md), [manual/silver-lemma-venv.md](manual/silver-lemma-venv.md), [manual/git-hooks.md](manual/git-hooks.md). A received library (§9b) installs `tools:embed tools:hooks` before its rebuild. |
| `rake "trickle:start[SLUG]"` / `rake "trickle:stop[SLUG]"` / `rake trickle:status` | `trickle:start` is `bin/nabu runs start crawl SLUG` (the same checks, run card and refusals); `trickle:stop` asks the source's crawl to stop by slug (`bin/nabu runs stop ID` does it by run card, and is the one way to stop the other long-run kinds); `trickle:status` prints the same roster as `bin/nabu runs roster` (§8c). `rake "trickle:sample[SLUG]"` is the wider sample alone (architecture §19): every 20th listed item not yet held (at most 40, at the lane's delay) asked through the lane's own fetch, the stored bodies parsed, and what stops printed on one line — the same sample a crawl start over the line takes before it files its request, and puts on the card (`Sample before the read`). | Network (start, sample). Runbook: [manual/trickle-runner.md](manual/trickle-runner.md). |
| `rake "db:snapshot[TARGET_DIR]"` | Online snapshot of every `db/*.sqlite3` into an existing, empty-of-those-names dir, one `VACUUM INTO` per file (WAL-safe; a plain copy under WAL is the corruption trap). Prints per-file size + elapsed and a SUMMARY line. A CACHE of derived state — it saves a rebuild's hours, never unique data. | Owner-fired. Refuses a missing/non-writable/occupied target and a running rebuild. Restore: `rake "db:restore[DIR]"` (next row). |
| `rake "db:restore[SNAPSHOT_DIR]"` | Put a `db:snapshot` back: each db file the snapshot holds is dropped WITH its `-wal`/`-shm` sidecars, then the snapshot copy is copied in. Prints a SUMMARY line with the stamp note (the restored catalog carries the snapshot's stamps — code merged since reads dirty to `rebuild --incremental --dry-run`). | Owner-fired. Refuses (nothing touched) an empty source, a running rebuild, or any process holding one of the files open — the holders are named. Design: `Nabu::Ops::DbSnapshot.restore!`. |
| `rake rebuild:census` | The full rebuild's BEFORE picture (§9a step 1): per-source documents/passages/fulltext membership, per dictionary-kind source its live entries, the library totals, every db file's size and the quarantine baselines, into `local/rebuild/census-<UTC stamp>.json` (never overwritten). | Seconds (O(1) aggregate reads + one grouped dictionary-entry count). Refuses a pre-054 catalog (`aggregates:backfill` first). Design: `Nabu::Ops::RebuildCensus`. |
| `rake rebuild:verify` | The full rebuild's AFTER proof (§9a step 3): ten labeled PASS/WARN/FAIL/SKIP checks — run, counts vs census, aggregates recount, fulltext coverage, stamps, fold storage, sizes, deleted-file readers, integrity, inspect-shaped text. Exit 1 on any FAIL. | Read-only. Heavy checks (integrity, inspect) announce their cost first; `QUICK=1` skips them, `FULL_INTEGRITY=1` swaps `quick_check` for `integrity_check`, `SAMPLE`/`SEED` size the recount. Design: `Nabu::Ops::RebuildVerify`. |
| `rake "diet:text_normalized[dry_run]"` / `rake "diet:text_normalized"` | The text_normalized diet's reclaim pass: catalog rows that store their search form in full although it equals `text` or SQLite's `lower(text)` take the `""` / one-byte `\u0001` sentinel in place (the loader already writes the slim form for every row it touches — migration 055 widened the `text_search` read seam). Batched in-SQL UPDATE by rowid window, one progress line per window. Run `[dry_run]` first: row counts per class + projected payload bytes, nothing written. | Owner-fired; the dry run is a full read of `passages` (size it like any full-table scan). Served `text_search`, content shas, revisions and the FTS index are unchanged. Resumable (cursor `db/text_normalized_diet.cursor`, ignored after a rebuild); one run at a time; refuses during a rebuild or on a pre-055 catalog; batches take the catalog write window, so syncs interleave. **The file does not shrink**: freed space returns to the OS only at VACUUM, the next full rebuild, or `db:snapshot` (VACUUM INTO) — the summary says so. `BATCH=<ids>` overrides the window (default 50,000). Design: `Nabu::Store::TextNormalizedDiet`. |
| `rake acquisition:probe` | Batch HTTP state checks for the acquisition plan's park / re-check conditions, from the instance board's `.docs/acquisition/probes.yml` (rows: `name`, `url`, `expect` = a status code, `any`, or a body substring, `note`); one `name → state (expect …) — as expected / CHANGED` line each, then the held-vs-searchable line (LIVE catalog passages — the indexer's own predicate — vs `passages_fts`, the withdrawn count printed beside them; both dbs read-only). | Network; informational (never exits 1 on CHANGED). One request per row, 10 s timeout, no retries, ≤3 redirects. No probe list = announced skip; `ACQUISITION_PROBES=path` overrides. |
| `rake coverage:yardstick` / `rake "coverage:yardstick[PATH]"` | The coverage table against an outside list: the catalog's derived language tables (`source_stats_languages`, `dictionary_stats`, `lemma_rollup`, `language_curve`, `lect_stats`) read against ISO 639-3's historical languages (type H, 215 codes in the 2026-12-20 table) — per language passages, documents, dictionary entries, gold and silver lemmas, earliest and latest century; the lists dictionary only / text only / under 5,000 passages / records, no text (catalogue records with no passage) / nothing held / held under a parent code (a stage or variety of another anchor in the lect registry); the ten largest languages' lemma layer; passages by period and by date basis; catalog codes placed on no ISO code. Writes `coverage-yardstick-<date>.md` into `PATH` (default `.docs/acquisition/`; a second run the same day overwrites) and prints a summary with the deltas against the newest earlier dated file. | Read-only, seconds (precompiled tables, no passage scan). The ISO table is a pinned copy at `local/reference/iso-639-3/iso-639-3.tab` with a README (URL, date, terms) — its terms forbid redistributing it from a public repository; `ISO_TABLE=path` and `CATALOG=path` override. No `.docs/` and no `PATH`: summary only. Design: `Nabu::Ops::CoverageYardstick`. |
| `rake coverage:yield` | Passages and dictionary entries per acquisition segment and per method, from the yield-record table of `.docs/acquisition/plan.md` (columns Segment, Method, Slugs live) against the catalog's per-source counts. | Read-only. No board or no table = announced skip; `BOARDS_DIR`, `CATALOG` override. Design: `Nabu::Ops::SegmentYield`. |
| `rake "mail:fetch[EMAIL_ID]"` / `rake "mail:fetch[EMAIL_ID,FILTER]"` | A maintenance task that saves a message's attachments byte-exact into the local intake folder `.docs/inbox/` — for binary deliveries (an archive) that a text-extracting mail reader cannot save. JMAP (RFC 8620/8621): the session, one `Email/get` for the message's attachments, one blob download each; `FILTER` keeps the attachments whose name contains it (case-insensitive). One line per file: name · bytes · sha256. | Network; read-only against the mailbox (no method that changes anything is ever called). Token: `email.download_token` in `local/config/settings.yml` (a Fastmail API token of type JMAP, read-only scope); absent = one line naming the key and file, exit 1; the token is never printed. Names are reduced to a safe basename (no separators, no leading dots); the byte count must match the size JMAP reported; an existing file of the same name is "already present" when its sha256 matches and refused (both shas printed, nothing written) when it differs. Exit 1 on any failure. Design: `Nabu::Ops::MailFetch`. |
| `rake "mail:draft_attach[DRAFT_ID,PATH]"` / `rake "mail:draft_attach[DRAFT_ID,PATH,anywhere]"` | Attaches one local file to a saved draft (a message in the mailbox whose JMAP role is `drafts`). JMAP cannot edit a message in place, so: the session, one request with `Mailbox/query` + `Email/get` of the draft, the file's blob upload, then ONE `Email/set` that creates the draft's copy (header fields, recipients, keywords, mailbox, thread references, every body part reusing its blob) with the file as an attachment part AND destroys the original — never two copies side by side — with an `Email/get` of the copy in the same request. Prints `DRAFT_ID → NEW_ID`, then the recipients, subject and attachment list (name · type · bytes) as read back from the server. | Network; changes the mailbox but NEVER sends (no submission method or capability is ever named; a test inspects every request). Refused before any change: a message outside the `drafts`-role mailbox, an unknown id, a file of the same name already attached, a PATH outside `.docs/artifacts/` unless the third argument is `anywhere` (symlinks resolved first), a missing, empty or over-20-MB file. Token: `email.drafts_token` in `local/config/settings.yml`, else `email.download_token`; it needs Fastmail's Email scope with write access (not read-only) — submission stays off; a read-only or forbidden token is named plainly with the scope to grant. If the server refuses the copy but removes the original anyway, the original is re-imported from its own raw blob; if the original will not go, the copy is taken out again. Exit 1 on any refusal. Responses are spec-shaped fixtures (`test/fixtures/jmap_drafts`). Design: `Nabu::Ops::MailDraftAttach`. |
| `rake builders:kinds` | The kind axis alone: after a change to `config/kind_map.yml` or `config/kind_classes.yml`, re-projects every document's kind and the kind statistics from the live catalogue, without the whole builder pass. | About a minute on the full library (2.9 million documents). Applies pending migrations first. No source is re-parsed and no stamp moves. |
| `rake lects:ladders` / `rake "lects:ladders[PATH]"` | The ladder audit: every language the lect registry holds (each non-family anchor, with its descent chain of `parent:` anchors), read against the historic stages an outside list names for it — Glottolog 5.4's tree (a pinned extract, `config/glottolog/languoids.csv`, CC BY 4.0; a languoid is a stage when its name carries a period word or a date), ISO 639-3's historical class as corroboration only, and the declared table `config/lect_ladders.yml` (stages neither list carries, each with its basis; `not_stages:` for regional names that read like periods; `same_as:` for stages the registry mints under another name). Prints the missing stages grouped by Glottolog family — FAIL on the ladder of a language with held text (any catalog code resolving to its anchor), note otherwise — and the registry languages the extract cannot place. `PATH` also writes the report to a file. | Read-only, seconds. `LECTS`, `CATALOG`, `ISO_TABLE` override the paths; no catalog = held text unknown, no failures. `rake "lects:ladders_pin[languoid.csv]"` re-pins the extract from a downloaded full table (README beside the extract). Design: `Nabu::Ops::LectLadders`. |
| `rake boards:check` | The gate's board probes over the local, gitignored boards (`.docs/`): register numbering, watch-list staleness, the watch list swept since the open phase's adoption (its newest checked date no older than the adoption date in the phase's plan header; the stale rows named), no reply unread on a watched thread (each still-watched thread's GitHub timeline read through `gh api`, one read-only call per thread: a comment, a pull-request review or a close by someone else after the row's checked stamp and not followed by a post of ours fails, named with its link; a thread gh cannot read fails; the stamp may carry the sweep's UTC time, `checked 2026-12-27T13:05Z`, and with a date alone a reply of that same day counts as unread), phase-register freshness, incident and decision rows, acquisition duties, source readiness, rule liveness, lect ladders (a missing historic stage on a held language's ladder), proof cadence, backup age, run requests (a stale or hand-edited register, a request asked past its gate, an older-shape record); notes for embed staleness and ladder stages missing on languages without held text. | Stale = exit 1. No boards (a public clone, a worktree) = announced skip; `BOARDS_DIR` overrides. The replies probe needs the GitHub client signed in; without it, it skips in one line. |
| `rake boards:desk` | The owner's open actions, read live at the moment of the run: the mailbox's drafts (count, then subject, recipients and age each — JMAP, read-only, `Nabu::Ops::MailDrafts`); open pull requests on this repository and its sisters (`gh pr list`; a head branch that is a local branch of the sibling checkout is marked "made in this checkout"); the run requests (one line per asked card — name, title, estimate, limit, the answer to type — one per answered or running card, then the count ended since the last gate; read through `Nabu::Ops::RunApprovals`); the open decision items by number and title, headed "N open item(s) + M run request(s) asked"; each backup copy's age from the ledger. Every line carries its read time (UTC) and its source. | Network (mailbox, GitHub); read-only. A surface that cannot be read prints one "not readable — reason" line; no value is ever remembered or cached. Always exit 0 (a report, never a gate). Token: `email.download_token`, as `mail:fetch`; never printed. No boards = announced skip; `BOARDS_DIR` overrides. Design: `Nabu::Ops::DeskReport`. |
| `rake "bless[<attestation>]"` (alias: `stamps:rebless`) | Rewrite EVERY source's derivation stamp to assert current code — WITHOUT re-deriving. Escape hatch for fingerprint-formula or output-identical code changes, so a multi-hour rebuild isn't triggered by bookkeeping. | **Owner-only, dangerous.** Valid ONLY when the catalog's derived rows already match what current code would produce: right after a verified full rebuild, or after individually re-syncing every source whose output actually changed. Misuse = stamps that lie = silent under-derivation. The attestation argument (`i-verified-current-full-rebuild`) is the claim you must be able to make truthfully; the task refuses anything else. |
| `rake "stamps:rebless_by_proof[<attestation>,<sample>]"` | Rebless only the DIRTY sources whose code-only drift current code PROVES harmless: a deterministic stratified sample (default 20 per source) re-parsed without writing and byte-compared against the catalog; divergent sources stay dirty, named with the first diverging urn. For no-op refactors (pure moves) that dirty every stamp. | **Owner-only.** Attestation `i-verified-canonical-unchanged-since-stamping`: the proof covers code, not data, and a sample can miss a change aimed at a few documents. Never fetches. See §6 "Derivation stamps read all-dirty after a no-op refactor". |
| `rake stamps:digest_files` / `rake "stamps:touched[<base>]"` | The files the derivation fingerprint digests, by component; and which files changed since a base commit fall inside it, by component (adapters with the sources reading them). From git and the fingerprint's own lists, in seconds. | Reads only. `touched` exits 1 when the shared core, a migration, the fold rules, the alignment table, the index core or the fingerprint's formula changed. See §6 "Will this change dirty the stamps?". |
| `rake "stamps:rebless_by_diff[<base>]"` (`DRY_RUN=1` prints only) | Rebless only the sources whose drift is the fingerprint formula alone, proven exactly: the base commit's own code reproduces the stored stamp, and the running formula finds every file the source depends on (and the index code) byte-identical at the base and now. Parses nothing; the rest stay dirty, named with their blame. | Base defaults to the last completed full rebuild's recorded code revision. Base trees come from git objects, never the working tree. The real run refuses beside any other library writer and records a `stamp-diff` run in the history ledger. See §6 "… (by code diff)". |

### 8c. What is running — `nabu runs`

Long runs keep a run card under `local/runs/` (architecture §20): the
trickle crawls, the loads, both rebuild flavours, `index refresh`, `index
maintain`, `embed` and `lemma-enrich`. Those last four also ask the overlap
table at start: each refuses (one line, exit 1) beside a live rebuild,
`index refresh` / `index maintain` beside another live index writer, and
`embed` / `lemma-enrich` beside another live run of the same store.

`sync` and `index refresh` also print their index price before they
start. Past the ~15-minute inline budget, a command typed at a terminal
prints `longer than the inline budget — running; Ctrl-C stops it and
bin/nabu index refresh SLUG continues` and runs; off a terminal (a
detached run, a script) it refuses and asks for `--accept-long`. A
refresh over pending slices (a heal) is never refused for length. A
typed `--deadline` that cannot cover the forecast refuses everywhere —
no refusal ever suggests one: leave it off, and the index watcher kills
only a stalled writer.

A sync's index step writes only the rows of the documents its load
changed, and so does `index refresh` (the row-sha sidecar's diff) — a
source that also loads a dictionary lane (oracc, dcs, 84000, litopys,
the Brückner and Nippo lanes) included; its lane load adds only a
re-walk of the reflex closure (about 20 s) when an entry moved. A
sync's printed slice figure is the LAST run's, not a price, and it is
read only beside the rows that run wrote (the `fts_append` /
`fts_rewrite` timing inside it): a slice timing that recorded no rows
(the older whole-slice grain — oracc's 32 minutes of September) prints
as "not priced" at zero and never refuses the sync.

The CJK bigram lane (`db/fulltext-cjk.sqlite3`, the substring search of
the Chinese, Japanese and Korean shelves) takes a sync's changed rows
too, up to 10,000 a run; a larger change waits for the next rebuild,
with a `cjk bigram lane: … left to the next rebuild` line. A change the
main index already holds but the lane missed (a lane row written before
it took a sync's delta) is invisible to both the re-load and the
sidecar diff: `bin/nabu index refresh SLUG --document URN` (repeatable,
one source) re-derives exactly those documents' rows in every lane, at
the cost of their own passages.

| Command | What / when | Notes |
|---|---|---|
| `bin/nabu runs` / `bin/nabu runs show ID` / `--json` | Every run card, live first, then the queued ones, then the 20 most recent ended ones (`--all`: every one): state, kind, scope, pid, start and age (live) or duration and exit status (ended), who started it, the card id. A live trickle with no card (started by older code) gets its own line. `show ID` (an id or a unique prefix) prints one card in full: timestamps, heartbeat, the price announced at start, log path, result line. Reach for it before starting anything long, and whenever a run's fate is in question. | Read-only and quasi-instant: the cards plus a pid probe each. A card still `running` whose process is gone reads `died`; one whose declared heartbeat has gone silent for 5 intervals reads `stalled`; one past 2× its announced price reads `overrun`. `runs close-stale` is the separate ledger remedy (§11). |
| `bin/nabu runs roster [SLUG]` / `--detail` / `--json` | Every source whose adapter declares paced crawls, whether or not it ever ran here (same as `rake trickle:status`). By default a table at a glance: the summary line, then one row per source — source · state (marked `!` when the last load or slice failed) · held · remaining · unloaded (`0` all loaded, `—` unmeasured) · approval (time left, `spent` or `none`) · last event (date and one word: yield, zero-yield, exhausted, loaded, failed, …) — sorted running, stopped, never run, suspended, complete, each row cut to the terminal width (100 off a terminal). `--detail` prints two lines per source with the following: state — running (pid), stopped with the runner's own reason, died, complete (the crawl ledger marks every lane's cone exhausted), suspended by declaration with its reason, idle (crawled only by sync / rail steps), never run — held / remaining, then the unloaded backlog (`unloaded N`: payloads held now minus those held when the last load began; `unloaded ≤N` when only an upper bound is known; `all loaded`) — never `all loaded` over an index slice that is not current: `loaded · index PENDING` (a killed or crashed index step) or `index BEHIND` (loaded rows not yet indexed), with `heal: bin/nabu index refresh SLUG` on the command line — the last event, whether a written crawl approval stands, and the command to act (`runs start crawl SLUG`; `runs stop ID` while live; why no start applies when complete or suspended; `runs start load SLUG` when text is unloaded and no crawl runs). `SLUG` shows one source lane by lane. | Read-only and quasi-instant: declarations, the trickle state files, the crawl ledgers' last slices, the run cards, the approvals, the run ledger's last load and two cheap index probes per source (the slice's pending marker; whether its highest live passage — found from the source's document rows and index lookups, never a count of its passages — is in the index) — never a scan of `canonical/`; a count no slice recorded reads `unknown` (`?` in the table). The detail sorts live, stopped/died, never run/idle, complete/suspended. Runbook: [trickle-runner.md](manual/trickle-runner.md). |
| `bin/nabu runs start KIND SCOPE` / `start ID` | Detach a long run from the terminal. Kinds: `crawl SLUG` (the trickle, same as `rake "trickle:start[SLUG]"`); `load SLUG` (`sync SLUG --parse-only`, then `index refresh SLUG` when the source's index policy is deferred); `embed corpus` (`nabu embed`, priced over a cheap count of the unembedded passages); `lemma LANGUAGE` (`nabu lemma-enrich LANGUAGE`); `reuse SCOPE` (`nabu reuse build SCOPE`); `maintain corpus` (`nabu index maintain`); `index SLUG` (`nabu index refresh SLUG --accept-long` — one source's index slice, priced from its last refresh stages in the ledger; `runs roster` lists the refreshes owed, a slice left pending or a deferred source behind its loaded text); `sync SLUG` (`nabu sync SLUG --accept-long` — the fetching first read of a source that is no paced crawl, priced from the request count and pace its adapter declares, else unpriced; a `crawl` start on such a source is refused, naming this kind). `ID` starts a queued card — the load a crawl queued. Fetched text loads by itself: every crawl end measures the source's unloaded backlog and, whatever the run added and however it ended, a positive backlog queues a load card; a crawl started by the owner or under an approval then runs that load itself when nothing else writes (otherwise the card stays queued, the reason on it — `runs show ID`). A long crawl does not wait for its end: between slices, once the backlog reaches 500 payloads or a quarter of what the last load read (whichever is more) and six hours have passed since that load began, it pauses, loads and crawls on (an adapter may declare its own threshold). A load whose index step dies (its writer killed on a stall, or crashed) heals itself: the run prints one `HEAL` line and runs `index refresh SLUG` once more; only a second failure ends it failed, its result naming `bin/nabu index refresh SLUG` — which needs no flags over a pending slice. Detail: [manual/trickle-runner.md](manual/trickle-runner.md) "Loading what it fetched". | Each run is priced at start from the stage ledger (unpriced, said plainly, when it holds no timing) and asks the overlap table with its own kind; a load's price scales its parse by the payloads fetched since its last load and its index step by the rows those add (an append, or — past the rewrite ceiling — the whole-index rebuild, named in the price), and is unpriced, with the reason, when either part cannot be scaled;its log sits beside its card in `local/runs/`. The owner — a command typed at a terminal — starts any of them; anything else is the loop (`NABU_RUN_BY=loop` declares the loop at a terminal too; it never raises). The loop starts one under a matching answered request that the run as priced fits inside; holding none, the TOOL decides by the ask rule (architecture §20; `bin/nabu runs price KIND SCOPE` shows it): the job priced now from the ledger's rate table, the last sync and — a load — a 60-second parse sample; priced under the 30-minute line — or over it while the loop's unasked starts over the line since the last gate, with this one, total at most the phase allowance of one hour of price — it starts as the loop's own run, stopped cleanly at its limit (3× the price, 15 minutes at least, rounded up to 15 minutes); priced over it, `--what "…"` and `--follows "…"` (required; `--queue-row`, `--decision`, `--basket LABEL` optional) file a run request instead with the estimate, basis, limit and why it is asked — nothing starts, exit 1; without them the refusal names what is missing. `--hours N` may lower the limit, never raise it past 3× the price (refused); a load whose parse cannot be measured needs `--passages N`. The loop's `crawl` start is rehearsed before it is priced: a suspended or parked crawl, or one with no list and no way to fetch it, is refused before anything is asked, and a source holding no list fetches it first (`SLUG: crawl list fetched — …`) — so a crawl is priced from its list (pages × its delay) and no request is filed for a crawl that cannot start. A PRICED crawl the loop starts never asks, whatever its price: it starts at once, held to 3× its price by a limit its runner enforces (a clean stop between requests; the next start resumes), its card recording the loop, no request and the price, and it draws nothing from the phase allowance (it only fetches; the overlap table still refuses a second fetcher on one source). A crawl of unknown size is still asked; the tool then writes `--what` (the source's name and the price's basis) and `--follows` (`load SLUG`) when they are not given, and `--hours N` stays the caller's. The refusal otherwise names the closed or revoked approval, the other scope approved, the spent limit, the live sibling, or the price past the hours left. |
| `bin/nabu yes NAME [--hours N] [--passages N] [--bytes N] [--share PCT --of WHOLE] [--except NAMES] [--words "..."]` / `bin/nabu no NAME [--words "..."]` | The owner's answer to the loop's run request NAME (its name on the register; a basket's name answers every open item, `--except` leaving items asked; for one release an earlier number is accepted and the name printed back). `yes` answers an asked request (each limit given replacing the asked one) and STARTS the job at once, detached, through the kind's own start with the card as its approval — guarded to the card's limit and charged to it: `NAME: started (pid N) — sync NAME --parse-only; estimate ~…, limit …`, the log path, "the alarm rings when it ends". Beside a live catalog writer (or a rebuild) it prints `NAME: answered yes — queued behind load X (pid N); it starts by itself when that ends`: the child waits outside the limit, asking every 30 s. A basket answered whole runs its items one after another in one child, the alarm ringing once at the end. On a request whose run died, `yes` starts it again under the same card (the died run charged); on one whose run is alive it says so and starts nothing. At every end the outcome, the time used and the run's result line are written on the card and the register, and the owner's alarm (`alarm.command`) rings once. `no` refuses an asked request, or cancels an answered or running one (a live run under it stops at its next progress check, within a minute; a run waiting its turn never starts). | Owner-only: refused without a terminal (and with `NABU_RUN_BY=loop`), one sentence, before anything is read. Writes the card through `Nabu::Ops::RunApprovals`, the answer stamped with where it was typed, the date and the words. A refused start (a suspended crawl, an unknown source, a live run under the card) leaves the answer standing, says why and exits 1. |
| `bin/nabu requests [--json] [--ended N]` / `requests show NAME` / `requests render` / `requests withdraw NAME --reason "..."` / `requests gate` | The run requests (architecture §20): the register in the terminal — exactly the text of the register file, heading marks dropped: Asked, Answered and Running cards (what the job is, why it is asked, what it changes, its estimate and limit, what yes and no do, what follows by itself), then the Ended table (outcome, how it ended, used of the limit; every one since the last gate, then `--ended N` before it, default 20). `show` prints one card in full, `reconstructed` lines included; `render` writes the register file now; `withdraw` ends an asked or answered request with the reason in words; `gate` expires every request still asked and writes the gate mark (`local/config/run_requests/gate.yml`). A plain `bin/nabu sync SLUG` that finishes doing an answered request's job in full (a load when it loaded; a crawl when it fetched and every lane reached its cone's end; a sync when it fetched and loaded a source that is no paced crawl) closes that card; a step of a detached run closes nothing, its run ending its own card `succeeded`, one line `run request NAME closed: this sync did its job`. The older words `runs requests`, `runs approvals`, `runs release`, `runs revoke` are aliases for one release, each printing its new form; `runs approve` is removed (the owner starts a run with `runs start`). | Reads only, except `render`, `withdraw` and `gate` (anyone: they only reduce or re-describe). The register file is the path under `boards.run_requests` in the settings overlay (none = "register not rendered", said); every state change renders it. `rake boards:check` re-renders a stale or hand-edited register itself (a NOTE says so; it fails only when the render cannot be written) and fails on a request asked past its gate or an older-shape record. |
| `bin/nabu requests migrate [--supplement FILE] [--dry-run]` / `requests board PATH` | `migrate`: the one conversion of the older run records (`local/config/run_approvals/`, formats 1 and 2) into format-3 cards — named, mapped, joined to their run cards (and, for a job that ran outside its request, the ledger's run row), written through the gateway; the old folder removed only when read = written = valid. Prints `requests migrate: N read · N written · N valid · 0 left in the old shape`, the removal, the register line. `--supplement` gives, by old number, the fields the old records never carried (`what`, `follows`, `queue_row`, `decision`, `changes`), each listed under `reconstructed`. `--dry-run` prints the table and writes nothing; a second run prints "nothing to migrate". `board PATH` sets the register's path (`boards.run_requests`) in `local/config/settings.yml`. | `migrate` refuses — writing and removing nothing, exit 1 — on a record that does not read, a run card that is absent, or an outcome its records contradict. `board` edits the one line: every other line of the overlay is kept byte for byte, its mode kept, nothing of it printed (it holds a secret). |
| `bin/nabu runs price KIND SCOPE [--rates] [--passages N] [--json]` | What a loop start of KIND SCOPE would be priced now, its basis, what it changes (documents, passages, disk), the limit it would be stopped at, and whether the loop's start would run without asking or file a run request (architecture §20, the ask rule). `--rates` prints the rate table (computed live from the last 30 days of the stage-timings ledger). | Read-only: a load's price runs the adapter's discover and a parse sample time-boxed at 60 s over the fetched tree; a crawl never sliced is priced from its held list, and one holding no list fetches nothing here and says a start fetches it first; nothing is written. |
| `bin/nabu requests reprice` | Re-price every ASKED run request by the ask rule now: its estimate, basis, changes (with the disk figure), limit (3× the estimate; the limit asked at filing kept under `reconstructed`), why it is asked and when priced; renders the register once. | The loop's or the owner's: it only re-describes — never changes a state, withdraws or starts anything. A card now priced under the line stays asked and says "priced under the line today; kept because the owner has not answered". A card that cannot be priced is left as it was, the line saying why. |
| `bin/nabu runs changed [--since ID\|TIME] [--mark]` / `--json` | The cards whose state changed since the stored marker (new cards, moved states, a death), since a time (ISO 8601), or since a card's last event — the session's turn-start read. | Read-only except `--mark`, which stores the marker (`local/runs/read.mark`) after printing. With no marker yet it names every live or queued run. |
| `bin/nabu runs others` / `--json` | Every OTHER process on this box that writes or holds the library (sync, rebuild, index refresh/maintain, embed, backup, the lect writers, lemma-enrich, reuse build, `rake builders:*`, a paced crawl, a detached run) with its pid, start time, terminal and command line, whether or not the run register started it. | Reads `ps` only; exits 3 when at least one runs, 0 when none — the look to take before cutting a branch, merging into the main checkout or starting a live step. |
| `bin/nabu runs watch` / `--interval N` / `--once` | Poll the cards and print one line whenever a run's state changes (started, finished with exit status and result line, stopped, cancelled, queued, stopping, died, stalled, overrun); the first poll names every live and queued run. `--once` is the cron/hook check. | Reads only — never signals or restarts. `--once` exits 1 when a run that should be live reads died, stalled or overrun; `runs stop ID` closes a died card so it stops counting. Default interval 60 s. |
| `bin/nabu runs stop ID` | Stop a live crawl (its stop flag) or a detached load / embed / lemma / reuse / maintain run (SIGINT to its process group — the step in flight is interrupted; re-run to resume); cancel a queued card; close a card that reads `died`. | `--wait SECONDS` (crawl default 90, the others 30). Runs started in a terminal are stopped where they run. |
| `bin/nabu runs reconcile ID` | Close a card that reads `died` of a load / embed / lemma / reuse / maintain run whose own log ends in the `DONE` line of its last step — it completed, then died before its finish write: recorded finished, exit 0, at that `DONE`'s time, the result line saying it was reconciled from the log and when. | Refuses any other card or a log that does not show the run complete (`runs stop ID` closes that one as died). Writes only the card; an approval entry the run left open is settled by the approvals' own died-run accounting. |

---

## 9. Backup & the restore drill

The attic (architecture §8) protects the corpus against *upstream* deletion.
It does **nothing** for *local* disk loss — a dead SSD takes canonical/, the
history ledger, and the derived dbs with it. `nabu backup` is the answer the
concept always promised: **"restorable from an rsync backup with zero
services."** File-level, no database dump, no daemon — just files on another
disk that a bare `rsync` (or Finder drag) could restore. (Moving a
working library to another machine is a different job with its own
commands: §9b.)

### What gets backed up (the three-folder contract)

| Section | Source | Why it is in the set |
|---|---|---|
| `canonical/` | the universal asset | The fetched corpus — **including every `.attic/`** |
| `config/` | the project definition | Registries, rules, postures — what the corpus *is* |
| `local/` | THE INSTANCE | Owner shelves (`local/shelves/` — language, library, source, notes, lemmas, places), instance config (`local/config/` — rulings, grants, run requests, profile, settings), the ledger (`local/history.sqlite3` — the **only** copy of runs/pins/baselines/revisions/probes, the grant/creep historical mirrors, the `stage_timings` ETA history, 2026-08-19, and the backup record itself), the semantic vectors (`local/vectors.sqlite3`), the mined link layers (`local/mined-links.sqlite3`), the silver lemma cache, the reuse postings, run cards, standing proofs, crawl state. Every run names each of these homes with its size (`Backup::InstanceHomes`) |
| `.docs/` | the steering record | Owner working material with no other copy (owner ruling 2026-08-11) — non-contract, backed up by default |

**Nothing under `db/` is ever backed up** (owner ruling 2026-08-16, closing the
derived-db "convenience tier"): every derived store re-mints via `nabu rebuild` from
the three folders. The tier existed as a restore-time shortcut and hauled
~120 GB of derived db into every backup and every drill workspace — the cost
that drained the boot disk on 2026-08-15. A pre-2026-08-11 box whose ledger still sits
at `db/history.sqlite3` (non-derivable history, no other copy) is **refused up
front** — silently omitting the only copy would be the disaster — and told to
`nabu migrate-local` first: the ledger is a local artifact and rides inside the
`local/` section.

**Why file-level, not git mirrors.** The obvious "back up canonical/ by pushing
each slug's git to a bare mirror" silently drops the `.attic/` — it is a plain
directory inside the working tree, not a branch or a tracked path, and it holds
the documents that exist **nowhere else** (upstream scrapped them; the clone is
`--depth 1`). File-level rsync copies the attic for free. So: file-level, or the
backup is a lie.

**WAL sidecars.** The ledger runs `journal_mode=WAL` (architecture §5),
so while a connection is open a `history.sqlite3-wal` beside it holds recently
committed transactions the main file does not yet contain (plus a `-shm`
index). The `local/` **directory copy** carries live sidecars for free, and
each generation is written fresh, so a sidecar the source has checkpointed away
is absent from the new generation (restoring an outdated `-wal` next to a newer
main file would replay old frames over newer data).

### Generations, verification and the record

One command does the whole run, every step inside it:

1. **guards** — a target, a mounted volume (below), a target outside the
   library, the ledger and vectors at their `local/` homes;
2. **measure** — each folder's files and bytes, and what is NEW since the
   last generation (files not already there at the same size and mtime);
   the **space preflight** refuses when the volume lacks room for the new
   bytes ×1.1;
3. **copy** — into `TARGET/generations/<UTC stamp>/` with
   `rsync --link-dest` at the previous generation, so every unchanged file
   is a hard link and a generation costs only what changed. A target still
   holding the old single-copy layout (`TARGET/canonical`, …) is the first
   generation's link base — no second full copy — and is left in place;
4. **verify** — every file present when the copy began is checked in the
   generation (size and modification time; a symlink by its target); files
   written during the copy are counted, never failed;
5. **retention** — only after a verified run: the newest 7 verified
   generations stay, older ones (and unfinished ones older than the newest
   verified) are removed — only stamp-named directories under
   `TARGET/generations/`, nothing else on the volume;
6. **record** — a `backup_runs` row in the ledger: when, the target, the
   generation, the sections and instance homes with sizes, verified or
   not. A refused run (unmounted volume, no room) is recorded too, with its
   reason.

Measure, copy and verify each show one live progress line (rewritten in place
on a terminal, every 30 s in a log).

**The alarm.** Two copies are watched: the backup (this command — loud past
**7 days** since its last VERIFIED run) and the **second copy**, the
whole-library export for the other box (`nabu reconstruct backupset --whole
--export /Volumes/<drive>/nabu`, §9b — loud past **30 days**; the export now
checks its copy against the live tree and records itself as a `transfer` run).
A newer failed run never resets a copy's clock. The lines appear in
`nabu status`, `nabu index doctor`, `nabu health` (ANOMALY, exit 1) and
`rake boards:check` (STALE, exit 1), on a box with a backup target or any run
on record:

```
backup: last verified 2026-12-13 (today) → /Volumes/NabuBackup/nabu, generation 20261213T023000Z
⚠ second copy: no verified second copy on record (a whole-library export for the second box); run: bin/nabu reconstruct backupset --whole --export with a folder on the transport drive (no drive recorded: set backup.transfer in local/config/settings.yml)
```

The second copy's command runs as printed: it names the transport drive's
folder from `backup.transfer` in `local/config/settings.yml` when that is set
(`backup: {transfer: /Volumes/<the drive>/nabu}`), else the folder of the last
recorded export; with neither, it says the drive is not recorded, as above.

`nabu backup --status` prints the ledger's latest runs, the generations on the
target (verified / NOT verified / unfinished, with sizes) and the same lines,
and exits 1 while a copy is overdue.

**The space forecast.** Beside the backup lines, `nabu health` and
`nabu index doctor` hold free disk against the largest whole-library pass —
the whole-index shadow (priced at the fulltext file's size, the stage
ledger's last `fts_shadow` time beside it) and a full rebuild (its 1.25×
headroom beyond what its drop frees). Below it, health reports an ANOMALY.
The same check runs as a preflight on every whole-index shadow: `index
refresh` refuses before writing, and an allowed sync holds the index step at
its decision (the held line names `bin/nabu index refresh SLUG`). The full
rebuild's own preflight (§9a) already blocks on a disk shortfall.

### The target: a mounted external volume

The destination is a path **under a mounted external volume**, wired in
the instance overlay `local/config/settings.yml` (box-specific values
never live in the repo):

```yaml
backup:
  target: /Volumes/NabuBackup/nabu
```

`--to PATH` overrides it per-run. The owner points this at the real backup disk;
swapping to different hardware later is **just this one line** — no code change.

Until the real disk is wired, a **virtual volume** simulates it exactly (same
`/Volumes` mount-point semantics, so the guard and the workflow are identical):

```sh
# Create a 20 GB APFS sparsebundle (grows as needed; adjust -size to taste).
hdiutil create -size 20g -type SPARSEBUNDLE -fs APFS \
  -volname NabuBackup "$HOME/NabuBackup.sparsebundle"

# Attach it — mounts at /Volumes/NabuBackup.
hdiutil attach "$HOME/NabuBackup.sparsebundle"

# Detach when done (or before ejecting/unplugging the real disk later).
hdiutil detach /Volumes/NabuBackup
```

With the volume attached, `backup: target: /Volumes/NabuBackup/nabu` (in
`local/config/settings.yml`) and a plain `nabu backup` works. When real
hardware arrives, `hdiutil detach`, plug in the disk (it mounts under
`/Volumes/<name>`), and change the one overlay line.

### The mount-point guard (why an unmounted target is refused)

This is the difference between a backup and a silent disaster. If the volume is
**not** mounted, `/Volumes/NabuBackup` is either absent or — worse — a bare empty
directory sitting on the **boot disk**. An unguarded `rsync` would happily write
the entire corpus there, reporting success, filling your boot disk; and then when
the real volume *does* mount, its mountpoint is **shadowed** by that stale
directory. You discover the problem when you need the backup and it isn't there.

So before any rsync, `nabu backup` verifies the target lives on a **real mount
point**: it ascends from the target to its volume root and checks that the
volume root's device id differs from its parent's (a genuine mount boundary). A
target on the boot disk ascends all the way to `/` with no device change — its
"volume root" is `/`, which is refused:

```
$ nabu backup                 # volume detached
backup: volume not mounted — refusing to back up onto the boot disk.
The target /Volumes/NabuBackup/nabu is not on a mounted external volume. …
(exit 1)
```

`--allow-unmounted` bypasses the guard for a **deliberately** local target (the
drill uses it; a same-disk scratch copy might too). Never pass it to the nightly
job — a failed nightly backup because the disk is detached is a *feature*: it
shows up red in the log instead of quietly corrupting your only copy.

`rsync -a --delete` is scoped to each section's **directory in the new
generation** (`…/nabu/generations/<stamp>/canonical`, `…/config`, `…/local`,
`…/.docs`), never to the volume root — so a file sitting beside the target is
never swept, and even with the guard bypassed the blast radius is contained.

### Usage

```sh
nabu backup                       # to the configured volume (guarded)
nabu backup --to /Volumes/X/nabu  # explicit target
nabu backup --dry-run             # measure and price the run, change nothing
nabu backup --status              # the record, the generations, each copy's age
```

Each run prints one line per section (files, size, new bytes, duration, ✓
verified), the instance homes it carried with their sizes, and a summary; any
section's failure or a copy that does not verify makes the whole run exit 1
with an honest per-section report (the generation is kept, marked NOT
verified, and never counted).

### Restore procedure (fresh machine, step by step)

The promise is a machine with *nothing* but a clone and the backup disk:

1. **Clone the repo and install deps** (this brings the code, the migrations,
   and the *committed* config — but not your data):
   ```sh
   git clone <nabu-repo-url> nabu && cd nabu
   bundle install
   ```
2. **Attach the backup volume** (`hdiutil attach …` for the sparsebundle, or
   just plug in the real disk).
3. **rsync the data back** from the newest verified generation into the
   checkout (`bin/nabu backup --status --to /Volumes/NabuBackup/nabu` lists
   the generations — it reads them from the volume, so it works on a box with
   no ledger yet; an older generation restores a file deleted before the
   latest run):
   ```sh
   G=/Volumes/NabuBackup/nabu/generations/20261213T023000Z   # the generation to restore
   rsync -a "$G/canonical/"  ./canonical/
   rsync -a "$G/config/"     ./config/
   rsync -a "$G/local/"      ./local/
   rsync -a "$G/.docs/"      ./.docs/    # if you keep working notes
   ```
   (Restoring *into a different root*? Point nabu at it without editing code:
   `export NABU_ROOT=/restored NABU_CONFIG=/restored/config/nabu.yml` and run
   the commands below from anywhere — `Config.load` honours both.)
4. **Rebuild the derived layer** — the backup carries no `db/` (owner ruling
   2026-08-16); one command re-derives all of it from the three folders:
   ```sh
   bundle exec bin/nabu rebuild
   ```
   Rebuild drops and re-derives catalog + fulltext + every derived lane; the
   ledger (`local/history.sqlite3`) rode inside `local/`, so run
   history/pins/baselines survive. Its preflight prints the price and
   the disk need before anything is written; on this box, which has no
   database yet, the disk line reads `no database here — nothing to
   drop` and estimates the build from `canonical/` (§9a step 2).
   The semantic vectors came back inside `local/` with the rest of the
   instance (`local/vectors.sqlite3`); a backup taken before they moved
   there lacks them, and then, after `rake tools:embed`, `nabu embed`
   re-earns them (a long, owner-fired run — [embed.md](embed.md)).
5. **Verify integrity:**
   ```sh
   bundle exec bin/nabu verify     # re-hash canonical against the catalog → exit 0 clean
   bundle exec bin/nabu health     # trends + golden-query replay against the live corpus
   ```

That is the whole fresh-machine path: clone, install, rsync, (rebuild), verify.
No services, no database server, no cloud. When the old machine still
works, §9b's whole-library transfer is the better route: it proves
every byte by digest on both ends and receives in one command.

### The restore drill — prove it without waiting for a disaster

`rake ops:drill` runs that entire chain **locally, against a throwaway copy**, so
you never find out at 3 a.m. that the backup wasn't restorable:

```sh
bundle exec rake ops:drill
```

It backs up the live tree to a tmp target (`--allow-unmounted`, because the tmp
target is same-disk on purpose), **restores** into a fresh tmp "machine",
**rebuilds** the derived db from the restored permanent folders, **verifies**,
**replays** the golden queries, and cross-checks the restored document/passage
counts against the source of truth (the live catalog). It only **reads** the
live corpus — backup is read-only on its sources — and writes exclusively under
a tmp workspace, so it is safe to run against the live install any time.

**Every drill is the derivability law's proof (sole mode since
2026-08-18 — the backup carries no `db/` to restore).** The restore is exactly the
three permanent folders; the rebuild re-mints every derived store from scratch;
and the report asserts the law oracles: the re-derived lect journal and
re-mined links match the live instruments, and the grant/creep gates answer
from `local/config/` with no ledger consulted (the `law` line). Run it as the
acceptance proof after any change to what the law covers — it rebuilds the
WHOLE corpus from scratch (hours on the live library), so schedule it
deliberately. `rake ops:drill_pure` remains as an alias. Output:

```
Restore drill
  backup     → /…/target  (4/4 sections, 61347 files, OK)
  restore    → /…/machine
  rebuild    quarantined 0 document(s)
  verify     clean
  golden     6 found, 0 lost, 0 skipped
  counts     source=61347 docs / 920766 passages  restored=61347 docs / 920766 passages  MATCH
  law        lects MATCH · links MATCH · grants quiet · creep quiet  (three-folder restore)
  => RESTORABLE
```

A non-zero exit (`NOT RESTORABLE`) means the backup would not restore cleanly —
investigate before trusting it. Run the drill after any change to the backup set,
the loader, or the rebuild path.

**Harness discipline (after the 2026-08-15 boot-disk drain).** The
drill's footprint is ~2× the permanent folders plus a rebuilt `db/` — a space
guard measures that against the workspace volume and refuses up front, with the
numbers (naming any leftover drill workspaces it finds), before a byte lands. A
failed backup section aborts before the restore (never an hours-long doomed
run); a designed refusal prints its message plainly, never a crash banner.
Every run logs to its own timestamped file under `~/Library/Logs/nabu/` (no
shell redirect needed; two same-day runs can never clobber each other's
evidence), and prints both the log and workspace paths first. **The drill
cleans its own mess:** at run start it sweeps every prior
`nabu-drill*` workspace — the small evidence files are salvaged to
`~/Library/Logs/nabu/salvage-<workspace>/`, the ~290 GB bulk dies. A **crash**
removes the workspace — an aborted run proves nothing and keeps nothing; the
log is the evidence. A **completed failing** drill keeps its workspace
(`report.txt`, `verify-issues.tsv`, the restored `machine/`) until the next run
supersedes it; `KEEP_WORKSPACE=1` additionally keeps it on success.

### The nightly backup job

`ops/launchd/com.nabu.backup-nightly.plist` runs `nabu backup` nightly (02:30 by
default, before the 03:15 verify). Install it exactly like the others (§3),
substituting the same two placeholders:

```sh
LABEL="com.nabu.backup-nightly"
DEST="$HOME/Library/LaunchAgents/$LABEL.plist"
sed -e "s#__NABU_ROOT__#$NABU_ROOT#g" \
    -e "s#__RUBY_BIN_DIR__#$RUBY_BIN_DIR#g" \
    "$NABU_ROOT/ops/launchd/$LABEL.plist" > "$DEST"
plutil -lint "$DEST"
launchctl bootstrap "gui/$(id -u)" "$DEST"
launchctl kickstart -k "gui/$(id -u)/$LABEL"        # fire once now to prove it
```

Because the guard exits 1 when the volume is detached, a nightly fire while the
backup disk is unplugged lands as a clear failure in
`log/backup-nightly.err.log` — exactly the signal you want. Wire an ntfy hook
(§7) on that job if you want to be pushed the news.

---

## 9a. The full rebuild — census → rebuild → verify

The full `nabu rebuild` drops `db/catalog.sqlite3` and the fulltext family
(main file + lane files, each with its sidecars) and regenerates them from
the three permanent folders — hours at library scale. It is always
owner-fired. Three commands, in order, each with what to expect:

1. **Capture the before picture.**
   `bundle exec rake rebuild:census`
   EXPECT: `SUMMARY rebuild:census — <N> passage sources · <D> documents · <P> passages · <E> dictionary entries over <K> dictionary source(s) · <B> flagged fulltext-behind (the loaders' write-time flag, not an index probe; membership recorded for <M> of <N> passage sources) · <F> db file(s), <size> → local/rebuild/census-<UTC stamp>.json`.
   Seconds (it reads the O(1) `source_aggregates` rows, counts the live
   dictionary entries per dictionary-kind source in one grouped pass, and
   stats the db files). The behind figure is the loaders' write-time flag,
   not a probe of the index: a source whose membership is not recorded
   (NULL — never refreshed since the aggregates were backfilled) is
   neither behind nor current, hence the `membership recorded for` count
   beside it. A pre-054 catalog is refused — run `bundle exec rake aggregates:backfill` first.
   The rebuild also takes this census ITSELF at its start (step 2), so
   this step is optional; run it when you want a before picture at some
   other moment. The vector store is measured where it lives
   (`local/vectors.sqlite3`, or `db/` on a box that has not moved it yet).

2. **Run the rebuild.**
   `bin/nabu rebuild`
   EXPECT, before anything is dropped: `rebuild log → ~/Library/Logs/nabu/rebuild-<stamp>.log`,
   then the preflight — the summed price over the ledger's latest rebuild
   rows (`price: ~<total> summed over <n> of <m> stages`, unpriced stages
   named, the last completed full run's wall time beside it; a source load
   is priced from its latest FULL load: its rebuild row, unless a sync
   after that row loaded at least as many documents as the rebuild row
   did (the sync run's added + updated) — then that sync's load prices it,
   shown `~1h06m (full sync load <date>)` and counted apart as `<k> priced
   from a later full sync load`; a no-change re-sync or a crawl's small
   slice never prices a load. A source added since the last full rebuild
   has no rebuild row and is priced from its heaviest sync load row
   instead — a first estimate, shown `~4m (sync row)` and counted apart in
   the price line as `<k> priced from a sync row`). Each load's stage line
   in the log, and the watcher's OVERRUN clock, read the same figure the
   preflight printed. Then the disk
   line (`need ≈ … available at the drop …`) and `writers: none`, ending
   `verdict: CLEAR`. On a machine with no database yet (a restore, or a
   received copy, §9b) there is nothing to drop, so the disk line reads
   `disk: no database here — nothing to drop; the build is estimated at
   ≈ … (<basis>)` and `need ≈ … (1.25× the estimate …); available …`.
   The basis is named: a carried transfer record's figure of the sending
   machine's databases when the checkout holds one
   (`reconstruction-manifest.yml`), else the canonical trees that record
   lists, else `canonical/` here — each of the last two times 1.5, the
   measured ratio of databases to canonical. A shortfall refuses the run
   as on any machine. `bin/nabu rebuild --dry-run` prints the same
   preflight (after the per-source plan) and changes nothing — the way
   to read the price before deciding.
   Once the preflight is CLEAR, the run takes its own census (`census →
   local/rebuild/census-<UTC stamp>.json` and its SUMMARY line, in the
   log; `census: skipped — no catalog to census yet` on a first build; a
   refused census is said and the run goes on), then drops and replays.
   Then the usual stage lines until the result block.
   Follow it from another terminal with `tail -f` on the printed log path:
   every stage opens with its estimate and closes with its elapsed, and
   the index watcher's lines (`still in <stage> — no progress tick for
   <n>m` once a minute while one long statement holds the run silent; a
   stall heartbeat after 10 min without a tick; an `OVERRUN` line when a
   stage passes 2× its estimate, again every 30 min — no kill is armed)
   land there too. The fulltext stage is told source by source:
   `fulltext index — <P> passages from <N> sources`, then one stage per
   source (`fulltext index — source k of N: <slug>, <n> passages (library
   rows a–b of P)`, its ticks counting that source's rows), an index merge
   as `fulltext index — merging index segments after passage x of P (in
   source k of N: <slug>)` (the engine's segment detail only under
   `--verbose`), and a lane's merge by its lane (`cjk bigram lane —
   merging index segments`). The indexer itself names each source as its
   passage pass reaches it, and that line fixes the source's position
   (a source the statistics lack prints the indexer's own line,
   `fulltext index — passages of <slug>, from passage <n>`). After the
   passages, each sub-stage announces itself (`fulltext index — after the
   passages, step k of 16: <name>`: char postings, lemma-table indexes,
   lemma frequencies, lemma surface forms, the trigram and cjk lanes,
   character and sign coverage, alignment refs, reflex roots, then the
   clarify, translations, token-gloss, annotations, gloss-lines and
   meaning lanes). The same lines name the incremental rebuild's whole
   index re-derive; a sync's first build of the index stays one line.
   **The silver lemmas are the first of the run's last stages.** The indexer only
   announces the local-lemmas shelf (`silver lemmas: shelf present, NOT
   projected …`); the line right after it says the rebuild projects the
   shelf itself (`note silver lemmas: this rebuild projects the shelf
   itself once the index and the lemma rollups are built — lat, syc,
   xct`). After the lemma rollups and the links stage, each language
   on the shelf is a stage of its own (`stage silver lemmas lat —
   projecting the local-lemmas shelf into the index`), run through the
   pass `nabu lemma-enrich LANG --index-only` runs: the shelf
   fingerprinted, the projection cache folded when the shelf moved, the
   rows inserted (the first language into the bare table, its indexes
   rebuilt after), the lemma frequencies, totals and surface forms
   counted up, and the lemma rollup re-derived for the sources the lane
   names — its lines (`indexed N passages (M silver rows) …`, `lemma
   rollup re-derived …`) in the log and on the terminal. The preflight
   prices each one (`silver lemmas lat ~43m`) from its last rebuild,
   else from the last `--index-only` run of that language (labelled);
   its wall time is recorded for the next plan. A projection that fails
   fails the run: the log's last line says the rebuild did not
   complete, and the ledger's run row reads incomplete with the error.
   No shelf, or a shelf with no lane, costs one line (`silver lemmas: no
   local-lemmas shelf with any lane at … — nothing to project`). Nothing
   needs to be run by hand afterwards. `rebuild --incremental` keeps the
   index, so it projects a language again only when the run dropped its
   rows — the index re-derived whole (no silver row of the language
   left) or a replayed source carrying that language (its index slice is
   rebuilt without silver) — and prints `silver lemmas lat: kept …` for
   the others; its dry run says which rule applies.
   - `verdict: BLOCKED` refuses before the drop and names the blocker: a
     writer (the catalog write window's holder, a fetch lock — a sync or
     trickle runner — or a sync/rebuild/index process with its pid) or a
     disk shortfall. Stop the writer, or free the space, and re-run step 2.
   - A run that dies (crash, kill, power) leaves its ledger row open:
     `nabu status` / `nabu index doctor` print the `⚠ rebuild … never
     completed` line and the log's last line says so. Every stage that
     returned is recorded on the run's row (`done_stages`). A run that
     stopped AFTER its loads reads `⚠ rebuild (full) started … stopped
     in <stage> (<reason>); every stage before it is built — nabu rebuild
     --resume runs the rest`: `bin/nabu rebuild --resume` drops nothing,
     skips the stages already done (the fulltext index is rebuilt only
     when its own stage never returned), reopens the replays' run rows
     and completes the same run row. The log's last line lists the
     stages a resume would run (`… runs the rest: verify, backup only`);
     a failed verification names each failed check just above it. A
     resume is judged by the content of the derivation code (every file
     the stamps digest, committed or not — its digest is recorded when the
     run starts), not by the commit: a fix outside the digest (the tail,
     the command, documentation) resumes, with one line `resuming on
     changed code outside the digest: N file(s)`; a change inside it
     refuses (`put it back to resume, or run nabu rebuild to build on the
     new code`). A run that stopped during its loads is refused too —
     re-running step 2 (drop-first) starts clean. The plan prices the
     verify stage from the last rebuild's own verify stage, and says so;
     before any rebuild has run it, it is unpriced and says why.

   **The run's last stages** (in the priced plan, in this order, after
   the links stage): one stage per lane of the lemma shelf (above); `form
   tables` (define's form tables, fresh lanes kept, and the lemma form
   index); `analyze` (the planner statistics, after the projection);
   `lects wal checkpoint`; `replay findings` (older replays' quarantines
   named from the catalogue's journal); `embed census` (the per-source
   vector coverage — the vectors outlive the rebuild, the count does
   not); `library state`; `verify` (step 3, run by the rebuild itself:
   its lines land in the log, its one-line verdict on the run's row and
   in the COMPLETED line; a FAIL fails the run and `--resume` repeats
   only the verification); `backup` (`nabu backup` to the configured
   `backup: target:`; with no target, or the volume not mounted, one
   line says so, nothing is measured or copied and the run stands —
   `nabu status` keeps its overdue line). The plan says which of these
   applies on the backup's own line: `no backup target configured — one
   line, costs nothing`, `the backup volume is not mounted — one line,
   costs nothing`, or `first copy, unpriced` on a box whose backup has
   never run (a first copy of canonical/ can take hours). The log's last line then reads `rebuild COMPLETED — … verified:
   N pass, … — nothing is left to run`. Every `rake builders:` task's work
   is one of the run's stages (the suite pins the list), so no builder
   is run by hand after a full rebuild.

3. **Prove it landed** — done by the rebuild itself as its `verify`
   stage; by hand, when wanted:
   `bundle exec rake rebuild:verify`
   EXPECT: one labeled line per check and
   `SUMMARY rebuild:verify — 10 pass, 0 warn, 0 fail, 0 skip in <elapsed>`; exit 0.
   The honest WARN: `readers` (below); it does not fail the rebuild. The
   honest NOTEs, each naming its reason while `stamps` stays PASS: a
   weak-identity source (never stampable — it re-derives on every
   incremental by design); a source whose ONLY stamp drift is `canonical`
   while its trickle runner is alive (`local/trickle/<slug>.pid` naming a
   live pid), counted as `moved by a live trickle crawl` (later arrivals
   load at the source's next sync); and a source whose ONLY drift is
   `canonical` with a sync run started after the rebuild completed (a
   crawl's own load, any sync), counted as `synced after the rebuild` and
   naming the run (syncs do not stamp; the next rebuild stamps it) — the
   same count takes a source FIRST loaded after the rebuild (no stamp, a
   later sync, and no rebuild runs row for it in the rebuild's window).
   Once code has moved since the rebuild's commit (the `run` line's
   `code <sha>`, the checkout's HEAD another), a stamp dirty on code
   (parser, fold, config, migration) is a NOTE when it is PROVEN the
   rebuild's own — that commit's code, extracted from git and run over
   the canonical identity the stamp records, reproduces it (the
   `stamps:rebless_by_diff` machinery, read-only): one line counts them,
   `N source(s): code they depend on moved since the rebuild's commit
   <sha> — the next incremental replays them`, naming the first twelve,
   and the summary reads `N dirty by code moved since the rebuild`. The
   same proof completes a later sync's excuse when code drift sits behind
   its canonical move. The two sentinels read the same way: the corpus
   builders' digest or the fulltext index core's, dirty because their code
   moved since that commit, is a NOTE (`the corpus builders' code moved
   since the rebuild's commit <sha>: the next incremental re-runs them`;
   for the index, `… re-derives it`) when that commit's code, extracted
   and probed alike, mints exactly the stored digest; otherwise the dirty
   line FAILs, naming both digests or why no proof ran. An unproven stamp
   FAILs, naming why; on the rebuild's own commit no proof is sought, for
   stamps or sentinels. Any other drift reason, or a canonical drift with
   neither explanation, still FAILs.
   The heavy checks announce their cost before they start (`integrity`:
   `PRAGMA quick_check` reads every page of every db file, and on SQLite
   ≥ 3.44 also runs every FTS5 table's own integrity check inside the
   pragma — read-only, so FTS5's separate `'integrity-check'` command, a
   write, is never needed; the progress line says which applies; `inspect`: one
   scan of the passages table) — `QUICK=1` skips both (SKIP lines), and
   `FULL_INTEGRITY=1` runs `integrity_check` instead (far slower: it also
   cross-checks every index). The checks: `run` (the latest full run
   completed), `counts` (per source vs the census — a document loss is
   explained only by the rebuild's own quarantines; dictionary-kind
   sources compare their live entries, where any loss FAILs because a
   dictionary run row counts quarantined files, not entries — the line
   names those files — and a gain is a NOTE; a census captured before
   dictionary counts existed reads `dictionary entries not compared`, a
   SKIP line, never a failure), `aggregates` (a seeded
   live recount of `SAMPLE` sources, default 8), `fulltext` (held vs
   searchable per source, the indexer's own count vs the held total, the
   cjk/trigram lane coverage), `stamps` (the incremental planner's verdict
   sweep: everything clean), `fold` (the `text_normalized` storage classes
   on a rowid-window sample: no stored fold equal to `text`/`lower(text)`),
   `sizes` (every db file vs the census, and the vector store at its
   current place under the same name), `readers` (no process still holds
   a deleted pre-rebuild db file), `integrity`, `inspect`. Any FAIL exits 1
   and names the source or file. A `readers` WARN is a long-lived `nabu
   mcp` still pinning the old files' blocks: its watchdog vacates idle
   handles — re-run the verify after a few minutes, or restart that client.
   The verify writes nothing but the stamps sweep's identity memos
   (`db/canonical_identities.json` and `db/git_identities.json`, derived
   and untracked, keyed relative to `canonical/` — the same memos
   `rebuild --incremental --dry-run` refreshes).

The per-source vector coverage (`bundle exec rake aggregates:embed_census`)
is re-filled by the rebuild's `embed census` stage; the task stays for a
census between rebuilds (after an embedding campaign).

**After syncs.** A sync refreshes its own source's lemma rollup and
century words, and a sync whose load changed anything ends by
refreshing the prepared tables that cost seconds (the findspot texts,
the tier runs, the lemma totals; a failure is one warning, never a
failed sync). The costly ones — the passage strata (about 15 minutes),
the century terms — stay marked behind for that source (readers read it
live, slower), and `nabu status` and `nabu health` print one line naming
each with its count of sources and `rake builders:behind`. `bundle exec rake
builders:behind` names every prepared reader table behind the library —
passage strata, century words and century terms, tier runs, findspot
texts, form tables — with what it lags, and refreshes exactly those;
`builders:behind[report]` only names them. The century terms are stamped
with each source's century words, so whenever either is behind both are
re-counted, the words first, and a line after the refresh says whether
the terms now answer for every source. The form tables are behind when
their own test reads a lane stale or unbuilt (a shared fold code change,
a new source file); until they are rebuilt `define` builds its form
index in memory on every call.

**Full or incremental.** The full rebuild above is the reference: it
drops the catalog and the fulltext family and replays every source.
`bin/nabu rebuild --incremental` keeps the catalog and re-derives only
the sources whose derivation stamp is dirty (their canonical tree, their
parser, the fold or config they read moved since they were stamped),
plus the builders and the index when their own code moved. Size it
first with `bin/nabu rebuild --incremental --dry-run`: one `clean` /
`dirty` line per source, the drift named, nothing touched. That verdict
list is the only sizing instrument for an incremental — the plain
`rebuild --dry-run` lists every source by definition, because the full
rebuild replays them all. A change to the shared derivation code
dirties every stamp, so its "incremental" is a full replay; §6 covers
the stamp cases that need no replay. An incremental needs an existing
catalog — a machine with no database takes the full rebuild.

**The disk model.** Drop-first, not shadow/swap-in: the old catalog and
fulltext files are deleted, then fresh ones written, so the run needs about
the size of what it replaces (the preflight prices 1.25× as a declared
margin) and gets it from free space plus the freed files. A dropped file a
process still holds open (a `nabu mcp` reader) frees nothing until it lets
go — when the run depends on those bytes the preflight probes the holders
and names them. Only a shortfall before the margin refuses.

**Readers pinning the old files.** The usual holders are the library's
own reader servers, `nabu server` and `nabu mcp`, which keep the catalog
and the fulltext files open for as long as they run. When they are why
the disk is short, the rebuild stops them itself; under `--keep-readers`
(and in a dry run) it refuses instead, saying so in its verdict (one
line, wrapped here):

```
verdict: BLOCKED — disk: the fresh build needs ≈ 297.5 GB (what it replaces) but only
163.8 GB is available at the drop — 136.9 GB of the dropped files stay pinned by
pid 4683 (`nabu mcp`, holds 136.9 GB) and pid 23722 (`nabu server --port 8790`,
holds 136.9 GB); with them stopped 300.7 GB is available at the drop:
a plain `nabu rebuild` stops them itself and starts the servers again at
its end (--keep-readers refuses instead)
```

A plain `bin/nabu rebuild` first reads each reader's command line,
working directory and listening port, then sends each one TERM, waits
up to 20 seconds for it to exit, reads the preflight again and runs on
that reading. Its last act — after a completed run, and after a failed
or interrupted one — starts each `nabu server` (and each `nabu mcp
--http`) again, detached, on the port it had, without opening a browser
(one line each: ``restarted `bin/nabu server` (was pid 23722, now pid …)
— http://127.0.0.1:8790/``; its output goes to `readers-restarted.log`
beside the run log). After an unfinished run one line says what the
restarted readers serve (`the rebuilt catalogue and index` or `a partial
catalogue and index`, and the stage the run stopped in). A stdio `nabu
mcp` is its client's to start: it is named as coming back at the
client's next call. A server that cannot be started is one plain line
and never fails the rebuild. `--keep-readers` stops nothing and refuses
as before (the old `--stop-readers` is still accepted and changes
nothing). Only
processes whose command line is `nabu server` or `nabu mcp` are ever
stopped, and only when stopping them alone clears the run (no writer
blocks it, and no other process still pins the files). Any other holder
is named with a plain `kill PID…` as the remedy and is never signalled
by the rebuild.

**The optional safety net.** `bundle exec rake "db:snapshot[/path/to/empty/dir]"`
before step 2 keeps a VACUUM INTO copy of the derived dbs (it costs their
size on the target volume); `bundle exec rake "db:restore[/path/to/that/dir]"` puts it
back — refused while a rebuild runs or any process holds a db file open
(holders named), each file dropped with its sidecars before the copy. The
restored catalog carries the snapshot's stamps; a rebuild remains the
reference restore path for db/.

---

## 9b. Moving the library to another machine — a carried drive

`nabu backup` (§9) is the standing insurance copy. Moving the library
to another machine is the `reconstruct` family's job: an export on the
sending machine writes a copy plus a record of every byte in it onto a
drive, the drive is carried across, and one command on the receiving
machine checks the copy, takes it in and checks it again. The full
design is the [Reconstruction Book](reconstruction.md) §7–§8; this
section is the operator's view.

### What each copy carries

| | `nabu backup` | `reconstruct backupset --whole --export DIR` | `reconstruct backupset --export DIR` (the combined set) |
|---|---|---|---|
| `canonical/` | every tree, attics included | every registered tree (modules too), each attic inside its tree | only the expensive trees — paced crawls, manual drops, trees whose last sync took 30 min or more (`--threshold`) — and the attics of the rest; everything else re-syncs on the receiver |
| `config/` | yes | no — it comes with the clone | no — it comes with the clone |
| `local/` (the instance, the semantic vectors inside it) | yes | yes | yes |
| `.docs/` (working notes) | yes, when present | yes, when present | yes, when present |
| rest of `db/` | never | never — the receiver rebuilds | never — the receiver rebuilds |
| proof | `rake ops:drill` (a full restore rehearsal) | a sha256 record of every carried tree (`reconstruction-manifest.yml` at the top of the export's folder), re-checked on arrival | the same record |
| destination | a mounted external volume (mount-point guard) | any directory, checked first (below) | the same |

Running copies travel stopped: the export leaves crawl pid files and
stop flags behind, a run card still marked running arrives stopped
(naming the command that resumes it), and a run request's open run arrives
closed. A crawl running on the sending machine is paused for the length
of its own source's copy and resumed afterwards. The export needs a
catalog on the sending machine (it reads the census and the canaries
from it).

### The whole library

On the sending machine, the drive plugged in (any folder on it will do):

```sh
bundle exec bin/nabu reconstruct backupset --whole --export /Volumes/Drive/nabu
```

It checks the folder before it sizes or copies anything — a directory or
creatable, on a mounted volume when under `/Volumes` (the refusal lists
the mounted ones), with room for what the copy still lacks — and refuses
in one line otherwise. The sizing, the copy and the digest each show one
live line: the path, its place among the paths, bytes done of the total,
the rate and the time left (in a log, one line every 30 seconds). The
copy is `rsync -a --delete` per entry, so a re-export to the same
folder resumes and prunes what the live tree dropped. It ends
`reconstruct backupset: wrote /Volumes/Drive/nabu/reconstruction-manifest.yml`
and names the receiving command, which takes no path.

On the receiving machine, in a fresh clone with `bundle install` done
and the drive plugged in:

```sh
bin/nabu reconstruct receive
```

No path to carry between the machines: with no argument it looks for
an export's record (`reconstruction-manifest.yml`) on every mounted
volume — at the top of each and one or two folders down, never deeper;
the system volume and unreadable folders are skipped — and names the
one it found in its first line. Several found: it lists each (folder,
the record's date, size, whole library or scope) and stops; name one,
e.g. `bin/nabu reconstruct receive /Volumes/Drive/nabu`. None found: it
says so and names the volumes it looked on. A path that does not exist,
or one holding an unexpanded shell variable (`'$D'` in single quotes
reaches the tool as the two characters `$D`), is named in one line
followed by what the mounted drives do hold.

Four numbered steps, stopping with one line at the first failure:
(1) the drive's copy is checked against its record; (2) it is copied in
— `local/` (the vectors inside it), every source tree with its attic,
`.docs/`, then the record itself beside `db/` — with `rsync -a`, never
deleting (an export written before the vectors moved into `local/`
carries them as `db/vectors.sqlite3`; they land at
`local/vectors.sqlite3`);
(3) the checkout is checked against the same record; (4) what remains is
printed, never run:

```
bundle exec rake tools:embed tools:hooks
bin/nabu rebuild          # hours-class; --dry-run first prints its price and disk need
bin/nabu reconstruct verify --against reconstruction-manifest.yml --strict
```

Before copying anything it refuses a checkout that already holds a
library (`db/catalog.sqlite3`), one holding an instance of its own
(files under `local/` the drive does not carry), a record that is not a
whole copy's, and a volume without room for the copy plus the rebuild
after it (the record carries the sending machine's database size; the
rebuild's preflight reads the same figure, §9a step 2). Interrupted —
Ctrl-C, which says so, or a hard kill — it is run again as it was: the
drive is re-checked and the copy continues without copying twice; temp
files a killed copy left behind are swept before the after-copy check. `--dry-run` checks the drive and lists the copy,
writing nothing.

### Part of the library — one source or a few

```sh
# sending machine (stop a crawl of SLUG first, or let the export pause it)
bundle exec bin/nabu reconstruct backupset --scope SLUG --export /Volumes/Drive/nabu
# receiving machine, in its own checkout, the drive plugged in
bin/nabu reconstruct receive --scope SLUG
```

The scoped export's record names its scope, and the receive looks only
for an export of the scope it is given.

`--scope` takes source slugs, desks, or the path classes `crawls`,
`manual`, `huge`, `attics` (and, for the export, `instance` — the
vectors inside it — and `notes`: those two are not taken in by a scoped
receive; they come with the whole copy), comma-separated. The scoped receive checks the
drive, copies the scope's trees (and, beside a crawl, its run requests and
run cards), checks the checkout, prints the crawl positions, records any
licence grant the copy carries, enables the received sources, and prints
each one's next command (`bin/nabu runs start load SLUG`, plus `runs
start crawl SLUG` where a crawl position arrived); it starts nothing. It
refuses a crawl running here, a crawl tree here newer than the drive's,
and a position this machine has already seen past
(`bin/nabu reconstruct positions` shows them; `--forget SLUG` is the
deliberate step back). Never crawl the same source on both machines at
once — the tools cannot see the other machine.

After the load, `bin/nabu reconstruct verify --against
/Volumes/Drive/nabu/reconstruction-manifest.yml --scope SLUG --strict`
compares that part alone with the sending machine — the receive prints
this line with the drive's real folder.

The combined set (`backupset --export` with neither `--whole` nor a
scope) comes in by the same command, in a fresh clone's checkout:
`bin/nabu reconstruct receive` (no argument: it finds the export on the
mounted drive) checks the drive's copy, takes the set in — all but its
attic-only entries — with the record beside `db/`, checks the checkout,
and names what follows. Once each re-synced source has had its first
sync, `bin/nabu reconstruct receive --attics` takes the attic-only
entries (it refuses an attic whose source has no tree yet); the Book's
§7 gives the whole restore order. A scoped copy that takes the instance
or the working notes is still restored by hand, as the export's closing
line says (naming the real folder): `bin/nabu reconstruct check --scope
SCOPE`, then `rsync -a /Volumes/Drive/nabu/ ./` in the checkout, then
`bin/nabu reconstruct check reconstruction-manifest.yml --scope SCOPE`.

### Rehearsing on one machine

`NABU_TRANSFER_VOLUMES` (folders separated by `:`) stands in for
`/Volumes` in the search `receive` and `check` make — a drill aid. A
scratch folder of pretend drives and two scratch clones (the sending
one with a catalog: a few sources enabled and synced) rehearse the
whole move without a second machine or a real drive:

```sh
export NABU_TRANSFER_VOLUMES=/path/to/scratch/vol
# in the sending clone
bundle exec bin/nabu reconstruct backupset --whole --export /path/to/scratch/vol/Drive/nabu-move
# in the receiving clone
bin/nabu reconstruct check
bin/nabu reconstruct receive
```

### Checking an arrival

- `bin/nabu reconstruct check [MANIFEST] [--root DIR] [--scope SCOPE]` —
  with no MANIFEST, finds the export on the mounted drive and checks
  the drive's copy (`--root DIR` checks DIR against it instead); with
  one (a record, or the folder holding it), checks under `--root`
  (default: this checkout). It re-digests each carried tree: one line per tree, `ok` / `MISMATCH` /
  `ABSENT` / `UNDIGESTED`, exit 1 on any of the last three. Working
  notes edited since the copy read `MISMATCH` — the notes moved, not the
  copy. A missing or malformed record is refused in one line.
- `bin/nabu reconstruct verify --against MANIFEST [--scope SCOPE]
  [--strict]` — after the rebuild: per-source counts against the sending
  machine (carried trees must match exactly; re-synced ones may drift
  but fail when unsearchable or more than 2% short; a source the
  sending machine recorded holding nothing is counted as empty there,
  not compared), the record's canaries probed in the index. With
  `--strict`, only failures exit 1.
- `bin/nabu reconstruct verify` (no record) probes the live library
  against the published census instead.

---

## 10. Reads during a sync/rebuild (WAL)

Reading the corpus while a sync, rebuild, or batch producer writes is
**supported and safe**. Every nabu SQLite file runs `journal_mode=WAL`
(persisted in the file; set idempotently on every read-write connect, so
pre-WAL dbs flip on their first open by current code), which gives N readers +
1 writer concurrently: readers see a stable snapshot, the writer never waits
for them. This closed the 2026-07-13 defect where a lingering `sqlite3
-readonly` session crashed a running `nabu rebuild` with
`SQLite3::BusyException` — in the old rollback-journal mode one reader's
shared lock could kill the writer's commit.

Ground rules:

- `nabu search/show/status` and MCP tools during an owner sync/rebuild:
  fine. You read the last committed snapshot; the writer proceeds.
- **Ad-hoc inspection: `sqlite3 -readonly` NO LONGER OPENS a WAL db when no
  writer has it open** (a readonly handle cannot create the `-shm` sidecar —
  found live 2026-07-13, first WAL flip). The inspection convention is now
  `sqlite3 db/<file>.sqlite3 "PRAGMA query_only=ON; SELECT …"` — reads
  succeed, any write attempt errors at the SQL layer ("attempt to write a
  readonly database", verified). `-readonly` still works while a writer
  holds the db (the sidecars exist then), but don't rely on the timing.
- Every connection (readonly included) carries a **10 s busy timeout**
  (`Store::BUSY_TIMEOUT_MS`), which covers what WAL does not: two *writers*
  overlapping (a batch producer committing while a sync runs) wait each other
  out instead of crashing — but don't *schedule* concurrent writers; the
  timeout is a shock absorber, not a queue.
- **A sync during a rebuild refuses at once.** The rebuild does not hold
  the catalog write window for its whole run, so a sync started mid-rebuild
  would load into the half-built catalog. Every catalog-writing sync —
  `nabu sync` in any flavour (`--parse-only` and `--fetch-only` included;
  both write the catalog's source row), `nabu quickstart`, and the shelf
  sync `nabu ingest` runs after writing its shelf (the shelf write stands;
  the next sync loads it) — checks first and, while a rebuild runs
  (the ledger's rebuild row RUNNING with its pid alive, or a live
  `nabu rebuild` process — the commit hook's and `db:snapshot`'s detector),
  prints one `sync refused — rebuild (…) RUNNING since … (pid …)` line and
  exits 1, without waiting. Re-run it once the rebuild ends. The trickle
  runner is unaffected: it writes `canonical/` only.
- Expect `<db>-wal`/`<db>-shm` sidecar files next to each db while any
  connection is open; the last connection to close checkpoints and removes
  them. Never delete or separate a `-wal` from its db by hand — backup handles
  the pair (§9).

### Query-planner hygiene — the post-load ANALYZE

The live catalog had **never been ANALYZEd** (found 2026-07-20): SQLite's
planner was picking index-vs-scan strategies off its hard-coded default row
estimates rather than the real distribution of a 62.8M-passage corpus. Since
2026-07-23 every write path refreshes `sqlite_stat1` so the planner works from
truth:

- **`nabu rebuild`** (full) always ANALYZEs the fresh catalog **and** the
  fulltext index at the end — the just-loaded db has no statistics at all.
- **`nabu rebuild --incremental`** ANALYZEs both whenever any source was dirty
  (a clean-swept run touched no rows, so the existing stats still hold).
- **`nabu sync`** ANALYZEs only after a **bulk** load — one that
  added/updated/withdrew more than `SyncRunner::ANALYZE_MIN_CHANGED_ROWS`
  rows. The bounded pass is minutes-scale (measured **148 s** at 62.8M
  passages in 2026-07, **~335 s** on the live library by 2026-12), so
  re-planning after the common 0-row skip-run would be pure waste; a
  maintenance touch of a handful of rows leaves the distribution
  representative. A sub-threshold sync prints nothing; a bulk one prints
  `analyzed catalog + index (planner stats refreshed, N.Ns)`.
- **The freshness window.** A bulk sync also skips the pass when the last
  completed one covering its scope (a sync's, a rebuild's or an incremental
  rebuild's `analyze` row in the stage ledger, stamped at completion) is
  younger than `SyncRunner::ANALYZE_FRESH_SECONDS` (60 minutes), and says
  so: `analyze skipped: the last catalog + index planner-stats pass finished
  12m34s ago (under the 60m00s window; --reanalyze forces it)`. A run of bulk
  syncs (seven dictionary syncs in a row once spent 39 minutes on seven
  identical passes) re-plans once. `nabu sync --reanalyze` forces the pass.

**Bounded, not full.** `PRAGMA analysis_limit = 1000` (`Store::ANALYSIS_LIMIT`,
SQLite's recommended value) caps how many rows per index the pass samples, so
ANALYZE stays bounded on a huge table instead of running unbounded.

**Why the fulltext index too, not just the catalog.** The catalog holds the
passages the planner most mis-estimated, but the fulltext db plans as well:
its `passage_lemmas` table is a **plain** table carrying **three** b-tree
indexes (`lemma_folded`, `urn`, `language`) that the `search --lemma`, etym,
and vocab joins choose between — a multi-index plain table is exactly where
`sqlite_stat1` decides the right walk. (The `passages_fts` / `passages_trigram`
FTS5 virtual tables run their own MATCH strategy and gain little from ANALYZE,
but the bounded pass over them is cheap and harmless.) So the ruling is
**yes** — analyze the index db alongside the catalog.

### The join-free probe pattern

A refreshed planner is only half the job; the query has to give it a shape it
can walk. The measured lesson: **probing through a join defeats an index
walk** — the planner drives from the join and scans. `Query::Random` measured
**4 m 45 s** sampling *through* the `passages → documents → sources` join
versus **0.4 s** probing the `passages` primary key bare. So **scope
join-free**: reduce the constraint to an **id-set** first (the candidate
`document_id`s for a source, prefiltered `withdrawn: false`), then filter the
big table by set membership on its own indexed column, and re-apply full
visibility at render. `Query::Random` (the `--random` sampler) and the
`ReflexViews`/`LemmaFrequencies` closures (which read the indexed
`passage_lemmas` slice directly rather than re-aggregating per query) are the
worked instances.

## 11. The postcondition checker & the post-sync review hook

Every silent failure this section exists for actually happened: a rebuild
crash left a half-loaded catalog nobody surfaced; a failed Coptic sync left
152 partial documents discovered days later; `fuzzy_index` sat flagged ON for
a day with no trigram table behind it; reflex extraction shipped with 0 rows
pending resync; and the standing 9,312 papyri quarantines shouted "parser
regression?" at every rebuild — exactly the noise a real regression would
drown in.

### The mechanical invariants (always on, in `nabu health`)

Bare `nabu health` now holds STATE against PROMISES beside its run-history
trends. Findings-only — a healthy library prints exactly what it printed
before, nothing new:

| Invariant | Fires when | Severity |
|---|---|---|
| last-run honesty | the source's most recent ledger run is `failed` (error detail printed) | loud |
| partial load | that failed run journaled provenance rows — it half-loaded | loud |
| synced-vs-populated | latest run `succeeded` + zero rows in the source's grain (docs/entries/records) — `enabled` deliberately ignored (the disabled-liv case) | loud |
| fuzzy-vs-trigram | `fuzzy_index: true` but the trigram index is absent/empty or the source is outside its built scope | loud |
| timeline-vs-rows | a timeline extractor family ships for the source, `document_axes` has 0 rows | loud |
| reflex-vs-rows | `Adapter.reflex_bearing?` true, entries loaded, `dictionary_reflexes` empty | loud |
| language census | reflex rows present, `language_names` census empty | loud |
| quarantine creep | the baseline has drifted above its low-water anchor (below) | soft/loud |
| pending migrations | catalog or ledger `schema_info` behind its migration dir | soft |

Projection diffs (declared expected counts) were considered and **skipped**:
no machine-readable expectation source exists (sources.yml counts live in
sign-off comments, which rot by design), and an `expected_docs:` key would go
stale at every ordinary sync. The zero-rows check plus the delta rules cover
what a projection diff would catch.

### The quarantine baseline (ledger migration 005)

The rebuild/sync quarantine WARNING is **delta-aware**. The ledger's
`quarantine_baselines` table keeps, per source:

- **baseline** — the errored count of the most recent ok sync/rebuild run.
  Auto-advances at every ok run, so each CHANGE is announced exactly once, at
  the run that changed it, and steady state is silent (the standing 9,312
  prints nothing).
- **anchor** — the low-water mark; set at first recording, advances DOWNWARD
  only. This is why auto-advance can't hide a slow creep: +5 a sync is one
  absorbed line each time, but `nabu health` watches baseline−anchor and
  flags the cumulative drift (the withdrawal-creep precedent: soft >5%, loud
  >15% of the anchor, small-number floor; from a zero anchor any drift past
  the floor is loud).

First run after the migration announces "baseline recorded" once, then goes
quiet. An IMPROVEMENT (owner triages quarantines away) pulls both values
down — the new lower level becomes the standard automatically.

### The post-sync review hook (optional, off by default)

```
bin/nabu sync <slug> --review CMD          # e.g. --review script/review-sync-claude
```

At sync end nabu assembles a JSON brief — schema `nabu.sync-review/1`:
source, fetched sha, load counts, quarantine state vs baseline, discovery
accounting, the mechanical warnings, and up to 5 freshly written passage (or
dictionary-entry) urns — and pipes it to CMD's stdin. CMD is ANY executable;
its combined output is relayed (`review|` lines) and its exit status is
reported honestly. **A failing hook never fails the sync** — the sync already
happened; the review is judgment, not a gate. No cloud dependency enters
nabu: the hook is a subprocess boundary.

The bundled example, `script/review-sync-claude`, wires `claude -p` with the
nabu MCP server (read-only) so the model can spot-read the sampled urns
(`nabu_show`) instead of judging counts blind, and answers in ≤6 lines
(verdict first). Swap it for a local model, a shell sanity check, or `tee` to
a log without touching nabu. A flag per invocation (not a config key) was the
deliberate choice: syncs in this library are owner-fired, and the visible
`--review CMD` keeps the subprocess boundary explicit with no standing config
to rot.

## 12. The release rail

Releases are cut by the owner (or the orchestrator at an owner-approved
gate); contributors never tag. The rail exists so a tagged version is
simultaneously citable (CITATION.cff → Zenodo DOI), announced (site News +
Atom feed), and documented (GitHub release notes) — one pass, no drift.

**One-time setup (owner):** link the repository to Zenodo
(zenodo.org → GitHub → flip `arvicco/nabu` on) BEFORE the first tag you
want a DOI for. From then on every GitHub *release* mints a versioned DOI
automatically; no per-release action.

**Per release (the gate checklist).** The steps are numbered by subject;
they RUN in this order: 1, 2, the owner's merge of the bumps, 7 (the
image built, pushed and public), then 4 (the release, which mints the
tag of 3 and starts the release workflows), 5, 8, 9, 10. Cutting the
release before step 7 fails the workflow's image smoke and registry job
on an image that is not there yet (v1.8.0 and v1.9.0 both did, and
their halves were fired again by hand).

1. **Green gate first.** `rake test && rake lint` exit 0 on the release
   commit; the phase-gate pull request body is written (it is the
   release-notes source of record — until 2026-08-02 the gate's worklog
   line served — a retired early-era record).
2. **CITATION.cff**: set `version:` to `X.Y.Z` and `date-released:` to
   today; bump `Nabu::VERSION` (lib/nabu/version.rb) to the same string —
   it feeds provenance `code_version` stamps and fetch User-Agents;
   **and bump `server.json` to the same `X.Y.Z`** (its `version` AND its
   OCI package identifier tag — ONE VERSION LINE, owner-ruled
   2026-11-07: the demo image's number IS the release number; the
   step-7 tag surfaces then follow via the pinned-tag guard, `rake
   demo:publish` refuses a drifted server.json, and the release
   workflow fails a release whose server.json was not bumped — its
   `mcpb` package's download URL carries the same number and moves with
   it; `test/ops/listing_bundle_test.rb` fails until it does); **bump
   `mcpb/manifest.json` with it** (its `version` AND the image tag in
   both `args` lists — the demo bundle the release workflow packs and
   attaches; `test/ops/demo_bundle_test.rb` fails until it matches
   `Nabu::VERSION`, and the workflow's bundle job fails a release it
   does not match).
   Commit all four on the phase branch, so the bumps ride the gate PR
   the owner merges (the loop never pushes to `main`).
3. **Tag** — only after the owner has merged the PR carrying the bumps:
   the tag is minted by the GitHub release itself, pointed at the merge
   commit by its full sha (`--target <sha>` in step 4), so no tag or
   commit is ever pushed to `main` directly. (v1.6.0, for example, tags
   the phase-102 merge commit.)
4. **GitHub release**: `gh release create vX.Y.Z --target <merge-sha>
   --title "vX.Y.Z — <theme>" --notes-file <notes.md>` — the notes are
   the gate PR's record distilled to prose: what shipped, honest numbers with as-of dates, the
   owner-queue caveats. (This is the step that triggers the Zenodo DOI once
   the repo is linked.)
5. **News entry — OBLIGATORY, and verified live** (owner ruling
   2026-07-22 after v1.2.0 shipped unannounced): add
   `site/news/_posts/YYYY-MM-DD-vX-Y-Z-<slug>.md` — the same
   distillation, academic register, numbers dated (contract:
   site/MAINTENANCE.md). The post's `date:` MUST be in the past at
   commit time — Jekyll silently drops future-dated posts
   (`test/site/news_posts_test.rb` fails the gate on one), and the
   same test fails while CITATION.cff's `version:` has no post whose
   title announces `vX.Y.Z` — so the bump and the post land together. The step is
   complete only when the item is VISIBLE on the deployed `/news/`
   page — check the live URL after the Pages deploy, not the repo. The
   Atom feed (`/feed.xml`) carries it to aggregators on the same deploy.
6. **DOI badge** (first release only, after Zenodo mints): copy the
   concept-DOI badge into README and the site About page.
7. **Demo image, RELEASE-SYNCED ONLY (owner ruling 2026-11-02):** the
   public demo image (ghcr.io/arvicco/nabu-ancient-corpora) is re-published only
   as part of a release — never per phase gate. **The image is built
   and pushed LOCALLY**: the demo slice needs this box's full library,
   which a GitHub-hosted runner never has, so the order is
   `rake demo:build` (a FRESH slice — a kept tmp/demo can be a stale
   release's), then the eval pack against that slice, every task
   passing (`bundle exec rake demo:eval MCP_COMMAND="env
   NABU_ROOT=$PWD/tmp/demo NABU_CONFIG=$PWD/tmp/demo/config/nabu.yml
   bundle exec bin/nabu mcp"`; the slice's sizes quoted in
   `eval/demo/README.md` and `eval/demo/pack.yml` are re-read from the
   new `tmp/demo/demo-census.json` at the next change to the pack), then `rake
   demo:publish` (self-contained: auth probe, builder, multi-arch
   verify, smoke — one command; the smoke fails when the image serves
   other tools than `mcpb/manifest.json` declares). A first push
   under a new package name lands PRIVATE on GHCR, and the verify and
   smoke run under the pusher's own login, so they cannot see it;
   `rake demo:publish` therefore refuses to report success until an
   anonymous (credential-less) pull of both tags works, naming the
   package settings page (Change visibility → Public) when it does
   not, and `rake demo:public` re-runs that check alone —
   `gh release create` (step 4) is run only after it passes. The GitHub
   release in step 4 triggers `.github/workflows/demo-release.yml`
   for the halves CI CAN do — the two-arch smoke of the release's own
   tag, the one-file bundle (`nabu-ancient-corpora-X.Y.Z.mcpb`, packed
   from `mcpb/` and attached to the release; step 8 tests it) and the
   MCP Registry publish (step 9). The deploy
   surfaces pin the RELEASED tag, never `:latest`: a `server.json`
   version bump also moves the image tag in `render.yaml`,
   `site/docker-mcp-catalog.yaml`, the README's install + deploy block
   (commands, editor badges and the Koyeb button — copy the links from
   the regenerated `site/_data/mcp.yml`) and the framework snippets in
   `docs/mcp.md` §4, and `rake site:data` re-projects
   `site/_data/mcp.yml` (the MCP page's commands and buttons) —
   `test/site/site_data_test.rb` fails until every surface agrees.

8. **Test install of the release's bundle — before the listing (owner
   ruling 2026-12-22).** Every release after 1.9.0: the one-file
   bundle the workflow attached in step 4 is installed in the Claude
   desktop app on this machine, asked one question, and removed again,
   and the box is left exactly as it was. Run it after step 7 (the
   image is public) and before step 9; a person or the loop replays it
   as written. `V` is the release number without the `v`:

   1. **A temporary directory, and the release's bundle in it:**

          V=X.Y.Z
          T=$(mktemp -d -t nabu-mcpb-test)
          gh release download "v$V" --repo arvicco/nabu \
            --pattern "nabu-ancient-corpora-$V.mcpb" --dir "$T"

   2. **The box's state, recorded FIRST** (Docker running; if Docker
      Desktop was not running before the test, note it — it is quit
      again at the end):

          ls -1 "$HOME/Library/Application Support/Claude/Claude Extensions" \
            > "$T/before-extensions.txt" 2>/dev/null || : > "$T/before-extensions.txt"
          docker image ls --digests --format '{{.Repository}}:{{.Tag}} {{.Digest}} {{.ID}}' \
            | sort > "$T/before-images.txt"
          docker ps -a --format '{{.ID}} {{.Image}} {{.Names}}' | sort > "$T/before-containers.txt"
          docker volume ls -q | sort > "$T/before-volumes.txt"
          docker network ls --format '{{.ID}} {{.Name}}' | sort > "$T/before-networks.txt"

      Also note the extensions the desktop app lists under Settings →
      Extensions (the folder above is where it keeps them).
   3. **Install:** `open -a Claude "$T/nabu-ancient-corpora-$V.mcpb"`,
      accept the install dialog (it warns that the bundle is unsigned —
      expected: signing needs a certificate in the owner's name), and
      leave the extension enabled. The first start pulls the release's
      image unless the box already holds it (step 7's smoke usually
      leaves it there; it is then used as it is — never removed,
      re-pulled or re-tagged).
   4. **One question, the answer read:** in a new chat, ask "Using the
      Nabu tools, show John 1:1 in the Greek New Testament." The answer
      is right when it quotes the verse — Ἐν ἀρχῇ ἦν ὁ λόγος, καὶ ὁ
      λόγος ἦν πρὸς τὸν θεόν, καὶ θεὸς ἦν ὁ λόγος — from a Nabu tool
      call (the reply names a passage URN). Any other outcome (the
      extension does not start, the tool errors, the verse is not
      quoted from the tool) is a FAIL.
   5. **Remove everything the test added:** delete the test chat;
      uninstall the extension (Settings → Extensions → Nabu →
      Uninstall); then, for each line of the after-state below that is
      not in the before-state, delete it — a container (`docker rm`), a
      volume (`docker volume rm`), a network (`docker network rm`), the
      image (`docker image rm ghcr.io/arvicco/nabu-ancient-corpora:$V`)
      only when `before-images.txt` does not hold it; an extension
      folder left behind under the extensions folder (`rm -r` that one
      folder only). Nothing listed in a before-file is touched. Quit
      Docker Desktop if it was not running before.
   6. **Compare the two states:**

          ls -1 "$HOME/Library/Application Support/Claude/Claude Extensions" \
            > "$T/after-extensions.txt" 2>/dev/null || : > "$T/after-extensions.txt"
          docker image ls --digests --format '{{.Repository}}:{{.Tag}} {{.Digest}} {{.ID}}' \
            | sort > "$T/after-images.txt"
          docker ps -a --format '{{.ID}} {{.Image}} {{.Names}}' | sort > "$T/after-containers.txt"
          docker volume ls -q | sort > "$T/after-volumes.txt"
          docker network ls --format '{{.ID}} {{.Name}}' | sort > "$T/after-networks.txt"
          for k in extensions images containers volumes networks; do
            diff "$T/before-$k.txt" "$T/after-$k.txt" || echo "STATE DIFFERS: $k"
          done

      and check that Settings → Extensions lists what it listed before.
   7. **The verdict, then the temporary directory removed:** the step
      PASSES only when the answer in 4 was right AND every comparison
      in 6 is equal (no `STATE DIFFERS` line). Record the verdict (the
      answer's first line and the comparison) in the release's notes
      of record, then `rm -rf "$T"`. A FAIL stops the rail here: step 9
      is not run and the listing stays as it was until the bundle is
      fixed and this step passes.

9. **The MCP Registry listing (`server.json`).** The workflow's
   registry-publish job publishes `server.json` to the official MCP
   Registry. Today it runs on the release event itself (step 4) and
   hard-fails ("manifest unknown") until the local push has made the
   release tag public, so when the release is cut before the push,
   re-fire it afterwards:
   `gh workflow run demo-release.yml -f jobs=registry-publish`. The
   first live release through this rail (v1.8.0) ran it in exactly
   that order. From the release whose `server.json` first offers the
   bundle beside the container, the job runs only after step 8 has
   passed for that release: the job reads `server.json`, and when it
   lists an `mcpb` package the release event publishes nothing (the
   run says so); fire it by hand with the command above once step 8
   has passed. The registry requires the bundle's sha256 beside its
   URL, and the file exists only on the release, so the committed
   `server.json` carries the URL without a hash: the job downloads the
   release's own `.mcpb` and fills the hash (`script/listing-bundle`,
   `Nabu::Ops::ListingBundle`) just before it publishes. `rake
   demo:register` refuses a `server.json` whose hash is not filled.

10. **The Glama listing's release:** a Glama release is the listing's
   OWN containerized build (their build spec installs Ruby into
   Glama's Debian base and starts `bin/nabu mcp` through their
   proxy) — it is NOT produced by the GitHub release. The admin
   page's auto-release option needs the Glama GitHub App
   (github.com/apps/glama-ai) installed on the repository to receive
   release events (their hosting documentation; a listing claimed
   via OAuth alone has no event source, and the option sits inert —
   observed at a release). The install is PROSPECTIVE only: GitHub
   delivers events published after it, nothing replays an earlier
   release event, so a release published before the install never
   auto-builds (observed: the install landed after a release and
   changed nothing for it). Such a release is made from the
   server's Dockerfile admin page (Deploy → create release,
   replacing the previous one) — or simply waits for the next
   GitHub release, which auto-builds at ITS version. Either way the loop
   verifies with ONE command: `bundle exec rake release:glama` —
   exit 0 says the released version is visible on the public listing
   (the grade prints beside it, informationally; a still-queued
   evaluation is not a failure). A start-requirement change (a gem
   wanting a new system library, a Ruby floor past the base image's)
   fails over THERE, not in our CI, and the listing's quality score
   is what the big MCP list's entry badge renders.

Between releases, phase gates that don't tag still add a News entry
(MAINTENANCE.md gate duty) — the News section tracks phases; releases are
the subset the owner promotes to a version number.

The site carries GENERATED pages that must be reprojected as part of the
gate site refresh (MAINTENANCE.md), so the committed, deployed site is
current: run `bundle exec rake site:refresh` (site:data + site:axes +
site:sources — the one-step gate refresh) to regenerate `site/_data/*.yml`,
the per-axis desk pages (`site/axis/<name>.md` + the `/axis/` index) and
the /sources/ corpus table (`site/_includes/sources_table.md`) from the live
registry and the read-only catalog counts, and commit the result before the release
push. The suite (`test/site/axis_pages_test.rb`,
`test/site/sources_table_test.rb`) fails if the pages have drifted from the
registry, so this is a green-gate precondition, not a
discretionary step.

## 13. Ingesting your own material

`nabu ingest FILE... [--collection NAME]` is the front door for local
acquisitions — scanned grammars, offprints, notes — onto the
`local-library` shelf (architecture §16), and the shelf's ONE sanctioned
write path. What it does, in order: sha-accounts the file (identical bytes
already catalogued anywhere in the shelf = honest no-op), COPIES it into
`local/shelves/local-library/<collection>/` (never moves — your original stays
put), derives metadata candidates mechanically (PDF Info metadata and a
first-page text sample via mutool where installed, filename heuristics
otherwise), has you confirm them, appends one entry to the collection's
`manifest.yml`, then runs the shelf's ordinary sync and prints the minted
urns plus a `try:` epilogue. Arguments may also be http(s) urls:
the file is downloaded first (redirects followed — archive.org's mirror
hop included) and then treated exactly like a local file, with the url
you gave recorded in the entry's `source_url:` lane; a failed download
is one named `FAILED` line — and aborts the batch (atomicity, below).

Operational notes:

- **Collections are urn segments.** The default collection is `inbox`;
  prefer `--collection <topic>` for anything you'd shelve deliberately —
  the collection name is frozen into the urn, so a later re-file is
  honestly a new document (the old one retires through the attic).
- **Three categorization modes.** Interactive prompts (TTY default; Enter
  keeps the prefilled candidate, `-` clears); `--assist CMD` pipes a JSON
  brief (`nabu.ingest-assist/1`) to any suggester command and prefills the
  prompts with its answer — the bundled `script/ingest-assist-claude`
  wires `claude -p` with the nabu MCP tools so `related:` urns are looked
  up, not invented; `--yes` plus field flags for scripted bulk drops.
  Assist output never lands unreviewed unless you also passed `--yes`.
- **License discipline.** Every prompt states the shelf default:
  `research_private` (MCP-excluded, never served, never redistributed).
  Silence in the manifest MEANS that class; pass `--license-class open`
  (or answer the prompt) only for genuinely open items.
- **Atomic, all-or-nothing.** Everything fallible — downloads,
  existence and no-executables checks (mode `+x` is refused; shelf
  material never runs), categorization, and validation of every field
  against the manifest's own rules (language tags included) — happens
  BEFORE any write to canonical/. A defect anywhere is one named `FAILED`
  line per problem, every other file prints `aborted`, canonical/ stays
  byte-identical, exit 1. Fix the input and re-run the batch. Interactive
  prompts re-ask with a one-line reason on an invalid answer (`-` clears
  the field), so a typo can't fail the batch. The one residual crash
  window (a hard kill between the copy and the manifest append) leaves an
  unmanifested file that the next sync's discovery census names loudly.
- **Same name, new bytes** is an ordinary revision — the copy is replaced
  and the sync records it; metadata corrections are manifest edits, not
  re-ingests.
- **`--shelf language CODE`** scaffolds a language dossier skeleton
  (name/family/context, same three modes) through `Nabu::LanguageShelf`
  and syncs the dossier shelf — a scaffold, not an editor; edit
  `local/shelves/local-language/<code>.md` directly afterwards and re-sync.

## 14. Annotating the corpus

`nabu note URN [TEXT]` is the owner's annotation lane — scholia of one's
own, keyed by ANY urn the corpus knows (a document, a passage, a range, a
dictionary entry), and the local-notes shelf's ONE sanctioned write path
(`Nabu::NoteShelf`, architecture §16). Notes are canonical memory: they
live as YAML files under `local/shelves/local-notes/<topic>.yml`; the catalog
only indexes them (`urn_notes`, rebuilt at every sync/rebuild). Once noted,
the urn's renders carry the note: `show` prints an
`owner note (topic, date): …` footer (a document also counts its
passage-note children), `define` prints entry notes after the body, `links`
shows an owner-notes lane, and the MCP surface serves notes by default —
withheld wherever the target document is withheld
(research_private/restricted), so a note never leaks a withheld text's
content frame.

Operational notes:

- **Three modes.** `nabu note URN "TEXT"` appends scripted; `nabu note URN`
  shows the urn's existing notes (a read), or — none yet, on a TTY —
  prompts for one; piped without TEXT it refuses honestly BEFORE any
  write. `nabu note --list [--topic T] [--limit N]` enumerates, oldest
  first.
- **The urn must resolve.** A miss is an error naming the urn (a note on a
  typo would sit unreachable forever). `--force` records a note on a
  not-yet-held urn deliberately — notes on planned material — and such
  notes read `(dangling)` at render until the urn arrives.
- **Topics are files.** `--topic` groups notes however you like (default
  `notes`; one file per topic, lowercase names). `--tags` rides a
  comma-separated tag list on the record.
- **Hand-edits are welcome.** The topic file is the record — edit it, then
  `bin/nabu sync local-notes` re-derives the index (per-file sha pins; an
  edited file reads as a soft "stale derivation" nudge at `nabu health`
  until the re-scan). A malformed edit quarantines that topic file loudly,
  naming file + entry; the gateway refuses to append into one until it is
  fixed.

## 15. Source dossiers — the local-source shelf

One Markdown dossier per REGISTERED SOURCE under `local/shelves/local-source/`
(architecture §16, shelf three): the shelf's `description` (1–3 sentences,
the load-bearing lane), `themes`, `key_works` urns, your prose, and
provenance-headed accretion sections. Served on `nabu list SLUG` cards,
the `nabu list --long` census, the grouped `nabu list --sources` map
(first sentence per source, under family headers derived from the
language dossiers — an optional owner-only `group:` front-matter key
overrides a source's derived group), and the MCP `nabu_status` payload.

The workflow:

1. **Seed once** (idempotent, safe to re-run after registering sources):
   `bin/nabu list --export-source-dossiers` (`--dry-run` previews)
   scaffolds a dossier for every registered source, descriptions seeded
   from existing prose (docs/library.md, sources.yml comments); where none
   exists the dossier is an honest stub and the report names it.
2. **Derive**: `bin/nabu sync local-source` re-scans the tree and replaces
   the catalog's `source_records` (rebuild replays it too).
3. **Edit** any dossier directly (or scaffold one:
   `bin/nabu ingest --shelf source SLUG`), then re-sync. Writes from code
   go ONLY through `Nabu::SourceShelf`, the shelf's sanctioned gateway.
4. **Gate-check**: `bundle exec rake site:check` at every phase gate
   (site/MAINTENANCE.md standing duty) — flags presence/mention drift
   between dossier descriptions and docs/library.md (a registered source
   with no dossier; a library-described shelf with no dossier
   description; an enabled described shelf the library never mentions).
   It checks MENTION, never verbatim wording, and never generates — exit
   1 lists the findings; the fixes are the seed command, a description
   edit, or a library.md row.

## 16. Terminal display — mark policies & the `--display` modes

The full reference is **[docs/display.md](display.md)** (what nabu strips
and why, plus the terminal-side setup — iTerm2's RTL toggle, fonts — that no
CLI can do for you). The operating summary:

- **What transforms exist**: per-language mark stripping driven by
  `config/display.yml` — Hebrew cantillation (accents U+0591–05AF; the
  vowel points and maqaf stay), OCS titla, Vedic accents on Devanagari
  text — plus RTL isolate wrapping for hbo/arc. Display-time only: the
  canonical store, the search index, `export` and the MCP surface are
  never touched, and search hits are identical under every mode.
- **Where it's configured**: `config/display.yml` (path overridable via
  `paths: display:` in `nabu.yml`). Delete the file and every command
  renders raw stored bytes. Unknown classes/languages in the file are
  named errors, not silent no-ops.
- **The escape hatch**: `--display full` on show/align/search/concord/
  parallels/cognates renders every stored byte, no transforms, no
  isolates. `--display plain` strips everything the language policy
  defines (consonantal Hebrew). Any applied transform is announced in a
  one-line footer (`display: cantillation stripped (--display full shows
  all marks)`); silence means the bytes are untouched.
- **Edition-level reading**: `--display reading` additionally
  simplifies per-SOURCE editorial apparatus on the `show` family —
  `sources:` in `config/display.yml` (Leiden `[…]` lacunae → `…`, SBLGNT
  apparatus sigla stripped, oshb ketiv/qere via `qere_display:
  qere|ketiv|both`) — and `--display diplomatic` shows the edition marks
  byte-honest; see docs/display.md §1a.

- **2026-07-18 additions**: `--display translit` romanizes (san→IAST,
  hbo/arc→SBL-style, chu/orv/bul→scholarly Latin); `--display mono` =
  default without per-token language coloring (`nabu show` colors
  code-switched tokens by their stored `lang` tag on a TTY; `NO_COLOR`
  honored); `pgl` letter-spaces Ogham with U+1680. Search-side, the
  cross-script fold (conventions §9) makes `धर्मन्`≡`dharman` and
  `vъsta`≡`въста` ONE query — **an index built before 2026-07-18 misses
  cross-script hits until one `nabu rebuild` (or per-source resyncs of
  the san/chu/orv/bul shelves) re-derives it.**
