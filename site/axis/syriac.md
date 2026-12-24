---
title: "Syriac — The Syriacist"
permalink: /axis/syriac/
description: >-
  The Syriacist's desk: its shelves, instruments, CLI recipes and terminal setup.
---

> The Syriacist — the Peshitta and the estrangela bookshelf.

The Syriac language desk: the ETCBC Peshitta and the Digital Syriac Corpus, riding beside the biblical hat by design.

New here? The [Quickstart]({{ '/quickstart/' | relative_url }}) sets up the library in minutes.

## The shelves

A source wears every desk it serves — these ten answer this desk. Holdings are read live from the catalog and dated; a shelf with nothing synced yet says so.

| Source | Holds | License | Status | Holdings <span title="read live from the catalog">(as of 24 December 2026)</span> |
|---|---|---|---|---|
| `bl-syriac-manuscripts` | texts | attribution | wired · manual | 577 docs / 15,490 passages |
| `etcbc-syriac` | texts | nc | wired · manual | 31 docs / 18,132 passages |
| `etcbc-syrnt` | texts | nc | wired · manual | 27 docs / 7,957 passages |
| `hmml-reading-room` | texts | attribution | wired · manual | 18,892 docs / 11,211 passages |
| `peshitta` | texts | nc | wired · manual | 65 docs / 31,341 passages |
| `sedra` | dictionary | nc | wired · manual | 35,891 entries |
| `syriac-corpus` | texts | attribution | wired · manual | 632 docs / 134,726 passages |
| `syriac-htr-gt` | texts | attribution | wired · manual | 273 docs / 20,706 passages |
| `syriaca` | feature module | attribution | wired · manual | Syriac authority records — places, persons and works |
| `wiktionary-syc` | dictionary | attribution | wired · manual | 3,911 entries |

**Languages on this desk** <span title="read live from the catalog">(live doc-or-entry counts as of 24 December 2026)</span>: `syc` 49,604 · `gez` 6,945 · `ara-Syrc` 2,598 · `ara` 797 · `amh` 343 · `ota-Syrc` 6 · `ota` 4 · `tr-Syrc` 2.

## The desk's instruments

- **The Syriac language desk:** the ETCBC Peshitta (Leiden VTS / Codex
  Ambrosianus, by book node) and the Digital Syriac Corpus — a millennium
  of Syriac beside the biblical hat.
- **Alignment works:** `ot` and `psalms` carry the Peshitta as the Syriac
  leg (`urn:nabu:peshitta:<siglum>`).

## Working the syriac desk

The generic desk surfaces — every desk answers to these, in working
order (enable once, sync, then query):

```
nabu enable syriac               # first time: put this desk's shelves in this box's profile
nabu sync syriac                 # fetch/refresh the desk's enabled members
nabu list --axis syriac          # the shelf census, this desk only
nabu axis syriac                 # the desk card: members, holdings, gold coverage
nabu search WORD --axis syriac   # a query scoped to this desk's shelves
```

This desk's own surfaces:

```
nabu align "GEN 1.1"                  # the Peshitta as one leg of the Old Testament hub
nabu align "PSA 22.1"                 # the Peshitta psalter, Masoretic-numbered and remapped
nabu show urn:nabu:peshitta:gn        # a Peshitta book document
nabu cognates ot --langs syriac,hbo   # Syriac against Hebrew, same-root verses
```


## Ask your model

With the [MCP server]({{ '/tools/#ask-your-model' | relative_url }}) connected, this desk answers conversational research questions. Each example ran live against this library:

- **“ܡܠܟܘܬܐ in the Syriac corpus?”** → `nabu_search ܡܠܟܘܬܐ (lang: syc)` — The Peshitta Mark ("a kingdom divided against itself…") beside homiletic prose from the Digital Syriac Corpus — vocalized and unvocalized spellings fold together.

## Terminal setup

- **Syriac (estrangela) is RTL** — the same terminal requirement as Hebrew:
  the iTerm2 ≥ 3.6.0 RTL toggle on (Terminal.app cannot). display.md names
  no dedicated Syriac font; use a Unicode font with Syriac coverage in the
  fallback cascade (Noto Sans Mono is the general recommendation).

The full guidance, per script, is on the [display page](https://github.com/arvicco/nabu/blob/main/docs/display.md).

---

One of the [32 research desks]({{ '/axis/' | relative_url }}); the flat shelf map is [The Library]({{ '/library/' | relative_url }}) and the reasoning is [docs/axes.md](https://github.com/arvicco/nabu/blob/main/docs/axes.md).
