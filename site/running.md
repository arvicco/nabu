---
title: Running a library
permalink: /running/
description: >-
  For whoever runs a copy of the Nabu library: growing it, keeping its
  sources current, backing it up and moving it, rebuilding the derived
  database, checking its health, the long runs, and the layers grown on
  the machine itself.
---

This page is for whoever runs a copy of the library. The reader's
commands — search, read, define, cite and the rest — are on
[Tools]({{ '/tools/' | relative_url }}); a first install is the
[Quickstart]({{ '/quickstart/' | relative_url }}). Each task here is one
command, run from the checkout; the full runbook — schedules, what each
failure means, every flag — is the repository's
[operations runbook](https://github.com/arvicco/nabu/blob/main/docs/ops.md).

## Growing the library

**Enable, then sync.** A library carries an enablement profile
(`local/config/profile.yml`): the shelves this copy has chosen to carry.
`bin/nabu enable NAME` adds a source or a whole
[research desk]({{ '/axis/' | relative_url }}) to it, `bin/nabu disable
NAME` takes one off (the data stays on disk), and `bin/nabu sync` fetches
only what is enabled, so nothing large downloads by accident.
`bin/nabu enable` with no name shows what is enabled.

```
$ bin/nabu enable celtic
$ bin/nabu sync celtic
```

**Keeping sources current.** `bin/nabu sync SOURCE` fetches a source
and loads it; a desk name syncs the desk's enabled sources, and `--all`
every enabled source on an automatic schedule. A sync never deletes:
files upstream removed are kept in the source's attic and their
documents marked withdrawn, and a sync that would withdraw more than a
fifth of a source stops before changing anything. `bin/nabu status
--remote` first asks every upstream whether it has changed, so a sync is
a choice made with the reason in view. On a new machine,
`bin/nabu quickstart` syncs a starter shelf (four sources, about
690 MB) and prints the first commands to try. The cadence — a nightly
backup and verify, a weekly sync and health check — ships as macOS
launchd templates in `ops/launchd/`, installed by hand when wanted
(runbook §1–§4).

A few sources sit behind a sign-in the upstream grants; `bin/nabu creds
set NAME` stores that user and password in the local settings (asked
with echo off, never in the shell history) and `bin/nabu creds list`
names what is stored without printing it. `bin/nabu version` prints the
Nabu version.

## Your own shelves

**Ingest** (`nabu ingest FILE...`) files your own material — scanned
grammars, offprints, reading notes — into the local library shelf: the
file is copied in (never moved), metadata candidates are derived
mechanically (PDF metadata, filename heuristics, sha256) and confirmed
interactively, with AI assistance (`--assist` pipes a brief to any
suggester command and prefills the prompts), or scripted (`--yes` plus
flags); the shelf then syncs and the new urn is printed. The command
also accepts http(s) URLs, downloading first (redirects followed) and
recording the given address in the manifest. Everything on
this shelf defaults to the `research_private` license class — catalogued
and searchable locally, never served or redistributed. The same command
scaffolds a language dossier (`ingest --shelf language CODE`) or a
source dossier (`ingest --shelf source SLUG`).

**Owner notes** (`nabu note URN [TEXT]`) record your own annotations —
scholia of one's own — against any citable URN the corpus knows:
documents, passages, ranges, or dictionary entries. The URN is resolved
against the catalog before anything is written; the notes live as plain
YAML on a local shelf, render wherever the target is shown (`show`,
`define`, `links`), and are served to AI clients under the same
withholding rules as their targets. A bare `nabu note URN` reads back
what you said; `--list` enumerates.

```
$ bin/nabu note urn:nabu:ccmh:mar:mt "Collate against Jagić 1883 before citing."
```

## Moving and safeguarding

**Moving the whole library to another machine** goes on a carried
drive. On the machine that holds the library, with the drive plugged
in:

```
$ bin/nabu reconstruct backupset --whole --export /Volumes/Drive/nabu
```

It checks the drive first — a path that is not on a mounted drive, or
a drive without room, is refused in one line before anything is
copied — then copies every source, your own shelves and settings, the
semantic-search vectors and your working notes, and writes beside them
a record of every byte copied. One progress line shows the path, the
bytes done of the total, the rate and the time left; for a large
library this is hours. It ends by naming the folder it wrote and the
command for the other machine. On the new machine, in a fresh clone of
the repository with `bundle install` done and the drive plugged in:

```
$ bin/nabu reconstruct receive
```

No path is needed: it finds the copy on the mounted drive and names it
in its first line (when the drives hold more than one copy it lists
them and asks for one, e.g. `bin/nabu reconstruct receive
/Volumes/Drive/nabu`). It checks the drive's copy against the record,
copies it in, checks the copy again, and prints the three commands that remain — the tool
install, the rebuild, and a final verify against the record — without
running them. It stops with one line at the first problem: a checkout
that already holds a library, a disk without room for the copy and the
rebuild after it, a file that does not match its record. Interrupted,
run it again and it continues. No source is fetched again on the new
machine. The full procedure is §9b of the
[operations runbook](https://github.com/arvicco/nabu/blob/main/docs/ops.md); the design is the
[Reconstruction Book](https://github.com/arvicco/nabu/blob/main/docs/reconstruction.md).

**Moving only some sources** is the same pair, narrowed with `--scope`
(source names or a desk, comma-separated): `reconstruct backupset
--scope SLUG --export /Volumes/Drive/nabu` on one machine, `reconstruct
receive --scope SLUG` on the other (it finds the copy of that scope on
the mounted drive). The receive enables the sources and prints
the command that loads each one (`bin/nabu runs start load SLUG`). A
paced crawl carries on from the point the copy reached; never run the
same crawl on both machines at once.

**Backup, and proving it restores.** `bin/nabu backup` copies the
permanent folders — the fetched sources with their attic of
upstream-deleted files, the configuration, your own shelves and the run
history — to the external drive named in `local/config/settings.yml`
(or `--to PATH`), one line per folder and a summary. When the drive is
not mounted it refuses with exit 1 rather than fill the internal disk.
The derived database is never backed up (a restore rebuilds it); the
semantic-search vectors, which no rebuild makes, live with your own
shelves and are carried with them.

```
$ bundle exec rake ops:drill
```

proves the backup restores by doing it — back up, restore into a
scratch folder, rebuild, verify, replay known queries — and ends
`RESTORABLE` or `NOT RESTORABLE`. It rebuilds the whole library, so it
takes hours. The fresh-machine steps are the
[restore guide](https://github.com/arvicco/nabu/blob/main/docs/restore.md).

## Rebuilding the derived database

Everything under `db/` is derived
from the fetched sources and the settings. `bin/nabu rebuild`
regenerates it from scratch (a second rebuild of the same sources
reproduces the passages byte for byte, by test) — hours on a large
library — after first
printing its price: the time summed from earlier runs, the disk space it
needs against what is free, and any other process writing to the
library. A disk shortfall or a running writer refuses before anything is
deleted; `bin/nabu rebuild --dry-run` prints the price and changes
nothing. A running `nabu server` or `nabu mcp` keeps the old files on
the disk until it exits; when that is what makes the disk short, the
rebuild stops them before it starts and starts each `nabu server` again
at its end, on the same port (a `nabu mcp` started by an assistant comes
back at the assistant's next call); `--keep-readers` refuses instead.
`bin/nabu rebuild --incremental` keeps the database and redoes
only the sources that changed; `--incremental --dry-run` lists them, one
`clean` or `dirty` line per source. A change to the shared parsing code
marks every source dirty, which makes the incremental as long as a full
rebuild.

The search index has two commands of its own: `bin/nabu index refresh
SLUG` redoes one source's slice of the index, the same step a sync runs,
and `bin/nabu index maintain` does the corpus-wide work a sync leaves
for later — the stale totals recomputed, the index's merge debt paid
down — in one announced run.

## Checking health

`bin/nabu status` prints one line per source:
what is held and its last sync, flagging only what needs a look.
`bin/nabu health` reads the run history and checks a set of invariants
— failed or partial loads, quarantine jumps, a known query that stopped
answering — and prints the findings only, with exit 1 on a serious one.
`bin/nabu verify` re-parses every fetched file and compares it with
what the database recorded, the check against disk rot and tampering;
it reads every source, so it runs long, and lists any mismatch with
exit 1. `bin/nabu index doctor` reports the search index: its segment
counts against the engine's limit, and which state of each source the
index serves. `bin/nabu reconstruct verify` probes the whole library
against the published census — counts, every source present, one search
probe per source.

## Long runs

**What is running.** Long jobs — paced crawls of slow sources, loads,
rebuilds, index work, the enrichment runs — each keep a run card.
`bin/nabu runs` lists them, live first: state, duration, who started
it, exit status; a run whose process vanished reads `died`, one past
twice its announced time `overrun`. `bin/nabu runs roster` shows every
paced crawl — held, remaining, what is not yet loaded, and the command
to start or stop it. `bin/nabu runs start crawl SLUG` detaches a crawl
that outlives the terminal and loads what it fetched by itself;
`bin/nabu runs stop ID` stops a run; `bin/nabu runs watch` prints a line
whenever a run changes state.

**Run requests.** A long job proposed rather than started — a load, a
crawl slice, an enrichment pass — is written as a request card: what
the job is, why it is asked, what it changes, its estimate and the
limit it is held to. `bin/nabu requests` prints the register of cards,
asked first; `requests show NAME` prints one. `bin/nabu yes NAME`
answers a request and starts the job at once, detached and held to the
card's limit (or one given in its place); `bin/nabu no NAME` refuses it,
or stops it if it is already running. Both are typed at a terminal by
whoever runs the library.

## Layers grown on the machine

**Enrichment campaigns** (`nabu embed`, `nabu lemma-enrich`) are the two
long runs you start yourself to grow the layers the reader's commands
use: `nabu embed` builds
and incrementally maintains the semantic-vector store behind
`search --similar`, and `nabu lemma-enrich` runs the local lemmatizer
over a language's uncovered passages to grow the silver tier. Both are
census-first (an honest count and time estimate before anything runs),
resumable at fine grain, and fully on-box; their tool stacks install
with one idempotent command each (`rake tools:embed`,
`rake tools:stanza[la]`). The plain-language write-ups:
[embed.md](https://github.com/arvicco/nabu/blob/main/docs/embed.md) ·
[lemma-enrichment.md](https://github.com/arvicco/nabu/blob/main/docs/lemma-enrichment.md).

**Scansion** (`nabu scan-meter`) runs the rule-based scanner over the
Greek and Latin dactylic verse: a line scans only when exactly one
pattern fits, anything else is left unscanned with its reason. Bare, it
prints a census; `--validate` scores the scanner against the held
hand-scanned lines, `--run` writes the scans to a local shelf and
`--project` makes them searchable (`search --meter`) as visibly marked
silver rows.

**Silver dates** (`nabu silver-dates`, October 2026) give
machine-suggested datings the same honest home machine lemmas have: a
local shelf written only through its gateway, projected into the
timeline as visibly-flagged *silver* rows only when you choose to
project them — never mixed into any surface that promises upstream dates, and
outranked by any upstream date wherever one exists.

**Postings for parallels** (`nabu reuse build SCOPE`) precompute, for one
source or urn prefix, every phrase the batch parallels run will probe,
so a corpus-scale `parallels --batch` scores without one index query per
phrase; `nabu reuse status` says whether a store is stale.

**Lect rulings** (`nabu lect …`, added 4 August 2026) manage the layer beneath language
codes: which historical stage of a language a document actually
attests, in [nabu-lects](https://arvicco.github.io/nabu-lects)
identifiers (`lat:med`, `akk:ob`, `grc:koi`). Hand rulings are kept as
plain YAML among your own settings (`local/config/lect_rulings.yml`),
which backups carry; the journal the tools read is derived from them
and the rules at every rebuild. Assignments come at three grains: `lect assign URN LECT` records a
single ruling; `lect apply-rules` compiles the ratified facet rules
(a CDLI period label, an AES corpus slice, a DCS Vedic school tag
names the stage of every document carrying it); `lect infer-dates`
assigns a stage when a document's date interval sits inside exactly
one stage band — containment, never overlap, so an inscription dated
across a stage boundary stays honestly unstaged. Both batch commands
render a full census under `--dry-run` before anything is written,
re-runs supersede only their own rows, and a hand ruling is never
overwritten by a rule. `lect check-dates` audits both directions:
dated documents a source holds that `infer-dates` would stage but was
never run over (a sync runs it for its own source; one whose staging
failed warned and left it), named with the command that
compiles them, and assignments whose document dates contradict the
assigned stage's band. The resolved lect is materialized as an ordinary
document facet, so `show` prints it, `search --lect` filters by it,
and the `language` card's stage ladder counts by it.

```
$ bin/nabu lect assign urn:nabu:perseus-latin:phi0119.phi001 lat:arch --note "Plautus"
$ bin/nabu lect apply-rules --dry-run
$ bin/nabu lect infer-dates --source edh --dry-run
$ bin/nabu lect check-dates
```

**The core layers of a source** (`nabu layer suggest SLUG`) print, for
one source, the census of what it carries for each of the library's
axes — stage, dating, places, script — the first step when a new source
is wired; `layer dates SLUG` and `layer artifacts` re-project the dating
and the artifact-script lanes from the settings.

**Published datasets** (`nabu data build SLUG --into PATH`) write one of
the library's derived datasets — tables, a licence-aware data package
and its README — into a clone of the
[nabu-data](https://github.com/arvicco/nabu-data) repository, and stop:
reviewing and publishing them stays with whoever runs it. `nabu data
list` names every dataset the rail can build.

**Paid models** (`nabu model-budget`) — the few lanes that may call a
paid model check a monthly spend table first; a month without a cap set
with `--cap` refuses every paid call.

## Installing the external tools

Semantic search and machine
lemmatization run on local Python tools, each installed by one rake
task that is safe to repeat: `bundle exec rake tools:embed` (semantic
search), `bundle exec rake "tools:stanza[la]"` (the lemmatizer, one
language per run), `bundle exec rake tools:hooks` (the repository's git
hooks), and `bundle exec rake tools:status` to see what is installed
where. There is no other install route — never a list of shell steps to
follow by hand.
