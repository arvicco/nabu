---
title: "Turkic — The Turkologist"
permalink: /axis/turkic/
description: >-
  The Turkologist's desk: its shelves, instruments, CLI recipes and terminal setup.
---

> The Turkologist — the runiform steppe to the Chagatai chancery, one literary continuum.

The Turkic historical lane, opening on ATMO's Jarring-collection Turki manuscripts (line-by-line TEI, Perso-Arabic with transliteration) and the kaikki Old Turkic / Old Uyghur / Chagatai extracts — the Wilkens Old Uyghur dictionary and the runiform inscriptions joining as their packets and asks land.

ATMO's manuscripts are Eastern Turki of the eighteenth to twentieth
centuries — Perso-Arabic text with a full Latin transliteration on every
line, marginalia served with their provenance marked — beside the Old
Turkic treebank, the Wiktionary extracts for Old Turkic, Old Uyghur and
Chagatai, and the West Old Turkic loanword dictionary.

New here? The [Quickstart]({{ '/quickstart/' | relative_url }}) sets up the library in minutes.

## The shelves

A source wears every desk it serves — these fifteen answer this desk. Holdings are read live from the catalog and dated; a shelf with nothing synced yet says so.

| Source | Holds | License | Status | Holdings <span title="read live from the catalog">(as of 12 December 2026)</span> |
|---|---|---|---|---|
| `atmo` | texts | attribution | wired · manual | 15 docs / 4,934 passages |
| `belgu` | texts | nc | wired · manual | 573 docs / 4,857 passages |
| `makhzan` | texts | nc | wired · manual | 30 docs / 3,762 passages |
| `ottoman-ocr` | texts | nc | wired · manual | 59 docs / 7,470 passages |
| `robbeetstriangulation` | dictionary | attribution | wired · manual | 3,173 entries |
| `savelyevturkic` | dictionary | attribution | wired · manual | 905 entries |
| `tr-wikisource` | texts | attribution | wired · manual | 3 docs / 214 passages |
| `turkic-pd` | texts | open | wired · manual | 4 docs / 2,069 passages |
| `ud` | treebank | nc | wired · manual | 104 docs / 343,083 passages |
| `westoldturkic` | dictionary | attribution | wired · manual | 480 entries |
| `wiktionary-ota` | dictionary | attribution | wired · manual | 10,016 entries |
| `wiktionary-recon` | dictionary | attribution | wired · manual | 376,415 entries |
| `wiktionary-trk-oat` | dictionary | attribution | wired · manual | 607 entries |
| `wiktionary-trk-pro` | dictionary | attribution | wired · manual | 1,151 entries |
| `wilkens-oui` | dictionary | attribution | wired · manual | 49,619 entries |

**Languages on this desk** <span title="read live from the catalog">(live doc-or-entry counts as of 12 December 2026)</span>: `oui` 50,065 · `ota` 10,110 · `tut` 3,173 · `trk` 1,385 · `trk-pro` 1,151 · `otk` 1,047 · `chg` 614 · `trk-oat` 607 · `lat` 12 · `deu` 2 … and 1 more (`nabu axis turkic` lists all).

**Carried in by multilingual packs** (`ud`, `wiktionary-recon` — whole-source members whose other languages ride along, as of 12 December 2026): `zho` 327,296 · `xcl` 8,544 · `sga` 6,691 · `gem-pro` 5,749 · `gmw-pro` 5,578 … and 42 more (`nabu axis turkic` lists all).

## The desk's instruments

No desk-specific instruments curated yet — the generic surfaces above apply.

## Working the turkic desk

The generic desk surfaces — every desk answers to these, in working
order (enable once, sync, then query):

```
nabu enable turkic               # first time: put this desk's shelves in this box's profile
nabu sync turkic                 # fetch/refresh the desk's enabled members
nabu list --axis turkic          # the shelf census, this desk only
nabu axis turkic                 # the desk card: members, holdings, gold coverage
nabu search WORD --axis turkic   # a query scoped to this desk's shelves
```

---

One of the [31 research desks]({{ '/axis/' | relative_url }}); the flat shelf map is [The Library]({{ '/library/' | relative_url }}) and the reasoning is [docs/axes.md](https://github.com/arvicco/nabu/blob/main/docs/axes.md).
