# Operating the library — the administrator's process map

*Every recurring process an instance administrator performs, each with
its commands and a link to the detail document. This page is the
index and the home of last resort: routines with a dedicated document
get a paragraph and a pointer; routines that had no public home until
now are written out here in full. Where truth lives is
[maintenance-and-extension.md](maintenance-and-extension.md); the
scheduled runbook (launchd jobs, backups, drills, releases) is
[ops.md](ops.md) — this page maps the processes across both and fills
the gaps between them.*

## 1 · The daily/weekly frame

The scheduled jobs, their cadence, red-job triage, notifications:
**[ops.md](ops.md)** §1–§7. Health is the pulse — `nabu health`
(catalog-side anomalies: staleness, added-collapse, quarantine creep,
unresolvable place refs, the golden replay) and `nabu health --remote`
(upstream probes + license drift). Anomalies are triaged when seen,
not accumulated; `nabu health --accept-creep <slug>` is the deliberate
acknowledgment, never the reflex.

## 2 · Adding a source (the whole lifecycle)

The decision procedure (is it worth holding? what license class?) is
[maintenance-and-extension.md](maintenance-and-extension.md) §4; the
build checklist (fixtures → conformance suite → adapter → registry)
is CLAUDE.md's adapter checklist in the repository root. What follows
the build is the part that was never written down:

**The first-sync verification round.** A new source's first real sync
is verifying, not routine — expected counts are stated *before* the
run (from the fixture census and any upstream row counts), then
checked against the store:

```
nabu enable <slug>            # sync refuses un-enabled sources
nabu sync <slug>              # the first real fetch + parse + load
nabu status                   # counts vs the stated expectation
nabu list <slug>              # the shelf card: languages, license mix
nabu show <urn>               # eyeball ~5 random passages against upstream
```

Triage every quarantine class the round surfaces the same day — a
quarantine at first sync is a parser gap or an upstream quirk worth
knowing, never a shrug. Read the upstream's license terms verbatim at
this round (the page can differ from the survey that scoped the
source; drift is caught exactly here). Only then flip `wired: true`
in `config/sources/` — the registry's "this source's first sync
was verified" bit. `nabu list wired|unwired|enabled|disabled|locked|unlocked`
filters the registry by any of the three state axes.

**Core-layer postures.** Every text source declares how it relates to
the four core layers before the suite passes it:

```
nabu layer suggest <slug>     # one report: lect / dating / places / script census
```

The report's numbers drive the declarations: a lect rule in
`config/lect_facet_rules.yml` or a posture row in
`config/postures/` (`identity` — the bare language code is the
claim — is an honest answer; so are `undatable` and `unplaced`).
Dating lanes can be projected without a re-parse (a sync stages its
own dated documents by date band itself, as `lect infer-dates --source`
does; a failure there warns and leaves the sync standing):

```
nabu lect infer-dates --source <slug> --dry-run   # then without --dry-run
nabu layer dates <slug>       # re-project one source's timeline lane
```

**Manual acquisitions.** Upstreams a machine cannot fetch follow the
manual-drop contract: `nabu sync <slug>` prints the instruction card
while `incoming/<slug>/` is empty; the human places the files; the
re-run validates, ingests, and sha-pins. Every such source has a
replayable document in **[manual/](manual/README.md)**.

## 3 · Keeping sources current

**Re-sync cadence** rides the ops schedule (ops.md §1); staleness
past a source's cadence shows in `nabu health`.

**Re-parse without refetch** — after a parser fix, the held canonical
bytes are re-read in place; no network, and the sha-skip census shows
exactly what changed:

```
nabu sync <slug> --parse-only
```

**The gazetteer refresh round.** The place gazetteers are held dumps
and drift upstream; refresh them together, reading the drift from the
derive counts (unchanged counts = zero drift):

```
nabu sync pleiades ; nabu sync trismegistos-geo ; nabu sync cigs ; nabu sync chgis
```

**Paced crawls and other long runs.** A source too large to fetch at
its upstream's pace in one sitting is crawled by a detached run that
survives the terminal: `bin/nabu runs start crawl <slug>` starts (or
resumes) it, `bin/nabu runs roster` shows every declared crawl in a
table — state, held and remaining, what is still unloaded, approval and
the last event (`--detail` adds the command to act) —
and `bin/nabu runs stop <id>` stops it. Fetched text loads by itself:
between slices once enough has accumulated, and at the crawl's end
(`bin/nabu runs start load <slug>` loads by hand). `bin/nabu runs`
lists every long run on the box — crawls, loads, rebuilds, index work,
`embed`, `lemma-enrich` — live first, with `runs watch` (one line per
state change) and `runs changed` (what moved since a marker) beside it.
Detail: [ops.md](ops.md) §8c and
[manual/trickle-runner.md](manual/trickle-runner.md).

**Fixture drift** — monthly, `rake fixtures:check`; a drifted fixture
is re-cut with `rake fixtures:refresh[<source>]` (network,
deliberate). Detail: ops.md §1, maintenance-and-extension.md §6.

## 4 · Rebuilds and the stores

`db/` is derived — a pure function of `canonical/` + `config/` +
`local/` — and `nabu rebuild` regenerates it wholesale;
`nabu rebuild --incremental` replays only changed sources. Both are
priced before they run: `nabu rebuild --dry-run` prints the full
rebuild's preflight (the summed price from the stage ledger, the disk
need, any writer that blocks it), and `nabu rebuild --incremental
--dry-run` the clean/dirty verdict per source ([ops.md](ops.md) §9a).
The etiquette that was previously only tribal:

- **Never census or report from a mid-rebuild catalog** — a partial
  db answers confidently and wrongly. Wait for the close-out.
- **A fresh full rebuild holds no withdrawn tombstones** — the
  durable history ledger keeps that record; an empty
  `search --withdrawn` right after a rebuild is correct, not a loss.
- **Restart any long-lived `nabu mcp` server after a full rebuild** —
  a server started before the rebuild can hold the deleted catalog's
  inode open (the disk fills invisibly; `lsof +L1` finds the
  holder). Current servers watch for the inode change and vacate on
  their own; restarting the client session is the belt to that
  suspenders.
- New index shapes arrive only at a full rebuild; the old shape keeps
  serving syncs until then (feature-detected, by design).
- **Parse fan-out:** audited sources replay their parses through a
  forked worker pool (`--parse-workers N`, else the
  `rebuild.parse_workers` setting, else cores − 1 capped); output is
  byte-identical at every worker count, and `1` is the serial path
  exactly. Sources whose adapter has not opted in always parse
  in-process.
- **The links stage carries clean scopes** on per-scope derivation
  stamps (producer code + params + member content identities) instead
  of re-mining everything every time; every 4th links stage — or any
  run with `--full-links` — carries nothing and self-checks the
  stamped scopes against a fresh mine, reporting any drift loudly in
  the summary line. Live batch link runs between rebuilds make their
  scopes re-mine once, by design.

Backup and restore: the three permanent folders are the backup
(`canonical/`, `config/`, `local/`); `db/` is never backed up.
**[ops.md](ops.md)** §9 (backup + `rake ops:drill`) and
**[restore.md](restore.md)** (the restore paths).

Moving the library to another machine on a carried drive is two
commands: `nabu reconstruct backupset --whole --export
/Volumes/Drive/nabu` on the sending machine, then `nabu reconstruct
receive` — no path: it finds the export on the mounted drive — in a
fresh clone on the receiving one (it checks, copies and re-checks, then
prints the tools install, the rebuild and the verify to run). A few
sources move the same way with `--scope SLUG` on both.
**[ops.md](ops.md)** §9b.

## 5 · Enrichment campaigns (owner-fired, long)

Each lane has its own explainer; all install their tooling through
`rake tools:*` tasks — `rake tools:status` is the board of what is
installed where:

- **Semantic search**: [embed.md](embed.md) — `rake tools:embed`,
  then `nabu embed` (delta-only after the first build; the first build
  of the literary core — ~4.9M passages — runs about a day),
  `nabu search --similar`.
- **Silver lemmas**: [lemma-enrichment.md](lemma-enrichment.md) —
  `rake tools:stanza[<lang>]`, then `nabu lemma-enrich <language>`.
- **Place mining**: [places.md](places.md) §"The mining loop" — the
  numbered census → mine → report → rule → re-mine script, with
  measured costs.
- **Person census** (the prosopography lane, deliberately gated):
  `nabu sync cbdb` derives the person index (~660k persons of Chinese history)
  and `nabu sync edh --parse-only` its second authority (EDH's ~93.6k
  persons attested on Latin inscriptions, one per attestation);
  `nabu person <name|cbdb:ID|edh:HD…/n>` serves the card;
  `nabu person mine <source> [<authority>]` runs the census-only name
  scan (any derived authority — cbdb by default, edh, elephantine, …;
  Han keys as substrings, alphabetic keys as whole words) — it writes
  nothing by design, and stays census-only until the numbers justify
  opening an apply lane. `nabu person candidates <source> [--dry-run]`
  mines person-name CANDIDATES from the source's own text (≥3
  occurrences, ≥90% capitalized) into labelled candidate edges — name
  forms, never person records; a recorded, rebuild-replayed scope.

## 6 · Periodic audits

- **The recalibration audit** — after any growth wave, every
  era-bound constant (caps, thresholds, "N sources" literals) is a
  stale census claim. `rake census:check` verifies the marker
  discipline (era-bound literals carry their census comments);
  re-measure the marked sites against the live catalog and re-stamp.
- **Timeline-lane hygiene** — `nabu health` surfaces dark lanes
  (dated documents whose source never registered a dates extractor)
  and malformed bounds; `nabu layer dates <slug>` re-projects a lane
  after the fix.
- **The library review** — [library.md](library.md) §10, the
  staleness pass over the shelf descriptions.
- **The license pass** — yearly, plus `license_watch:` URLs probed by
  `nabu health --remote` (ops.md §1).

## 7 · The site and the public numbers

Every library-wide number on the site comes from ONE generated file —
`rake site:refresh` regenerates the census SSOT and the axis pages
from the live catalog. Run it **after** catalog-affecting changes
land (syncs, re-parses, rebuilds), never before — the site publishes
the state, not the intention. Contract and full routine:
**[site/MAINTENANCE.md](../site/MAINTENANCE.md)**.

## 8 · The derived-dataset rail and releases

`nabu data list` / `nabu data build <slug>` produce the public
derived datasets (files only — never git); the producer contract is
**[nabu-data.md](nabu-data.md)**. Software releases and citation
follow **[ops.md](ops.md)** §12. Both end in identity acts —
publishing and releasing are decisions a human signs, by policy.

## 9 · Talking to the library

The MCP server (`nabu mcp`) and its read-only tools:
**[mcp.md](mcp.md)** — registration per client, the
restricted-source exclusion stance, and (per §4 above) the
restart-after-rebuild rule.
