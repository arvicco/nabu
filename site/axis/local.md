---
title: "Local — The Librarian"
permalink: /axis/local/
description: >-
  The Librarian's desk: its shelves, instruments, CLI recipes and terminal setup.
---

> The Librarian — the owner's own shelves: dossiers, library, notes, and the sources' own records.

The canonical-memory shelves (architecture §16): local-language, local-lemmas, local-library, local-notes, local-source.

**Main holdings** <span title="read live from the catalog">(largest first, as of 31 December 2026)</span>: Local library (`local-library`). The full table of sources is [below](#the-shelves).

New here? The [Quickstart]({{ '/quickstart/' | relative_url }}) sets up the library in minutes.

## The desk's instruments

- **The Librarian's own shelves** (architecture §16): language dossiers
  (`local-language`, the `nabu language` cards re-derive from Markdown),
  the owner's library of PDFs and scans (`local-library`), owner notes
  (`local-notes`), and curated source dossiers (`local-source`).
- These are the write-gateway shelves, fed by `nabu ingest` and `nabu
  note` — no dictionary, alignment or etymology coverage.

## Working the local desk

The generic desk surfaces — every desk answers to these, in working
order (enable once, sync, then query):

```
nabu enable local               # first time: put this desk's shelves in this box's profile
nabu sync local                 # fetch/refresh the desk's enabled members
nabu list --axis local          # the shelf census, this desk only
nabu axis local                 # the desk card: members, holdings, gold coverage
nabu search WORD --axis local   # a query scoped to this desk's shelves
```

This desk's own surfaces:

```
nabu ingest ~/scans/vaillant-1950-manuel.pdf --collection slavistics  # copy a PDF into the library, derive metadata, mint a urn
nabu ingest --shelf language CODE     # scaffold a language dossier
nabu note URN "a working annotation"  # attach an owner note to any urn; read it back with `nabu note URN`
nabu sync local-language              # re-derive the language cards after editing the dossiers
```


## Ask your model

With the [MCP server]({{ '/tools/#ask-your-model' | relative_url }}) connected, this desk answers conversational research questions. Each example ran live against this library:

- **“Is this language even covered here, before I conclude a word is unattested?”** → `nabu_status` — Per-source counts and recency, passages by language and license class, and what is excluded by default — the tool a careful model calls before trusting an empty search. Your own shelf notes ride show/define payloads wherever they touch a urn.

## The shelves

A source wears every desk it serves — these five answer this desk. Holdings are read live from the catalog and dated; a shelf with nothing synced yet says so.

| Source | Name | Holds | License | Holdings <span title="read live from the catalog">(as of 31 December 2026)</span> |
|---|---|---|---|---|
| `local-language` | Language dossiers | language dossiers | open | 656 dossiers |
| `local-lemmas` | Silver lemmas | silver lemmas | open | 160,251,954 lemma rows |
| `local-library` | Local library (PDFs, scans, articles — local shelf) | texts | research_private | 159 docs / 44,871 passages |
| `local-notes` | Owner notes on urns | owner notes | open | 2 notes |
| `local-source` | Source dossiers | source records | open | 856 dossiers |

**Languages on this desk** <span title="read live from the catalog">(live doc-or-entry counts as of 31 December 2026)</span>: `eng` 27 · `phn` 16 · `egy` 11 · `arc` 8 · `osc` 8 · `orv` 7 · `sga` 7 · `cel` 5 · `akk` 4 · `lav` 4 … and 40 more (`nabu axis local` lists all).

## Terminal setup

- Owner-authored Markdown, YAML and PDF — no ancient-script display
  concerns; the terminal default font suffices.

The full guidance, per script, is on the [display page](https://github.com/arvicco/nabu/blob/main/docs/display.md).

---

One of the [32 research desks]({{ '/axis/' | relative_url }}); the flat shelf map is [The Library]({{ '/library/' | relative_url }}) and the reasoning is [docs/axes.md](https://github.com/arvicco/nabu/blob/main/docs/axes.md).
