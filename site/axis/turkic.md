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

**Main holdings** <span title="read live from the catalog">(largest first, as of 2 January 2027)</span>: Wilkens (`wilkens-oui`) · Wiktionary Ottoman Turkish (`wiktionary-ota`) · OttomanOCR-search (`ottoman-ocr`) · A database of Middle Turkic documents (`middle-turkic`) · ATMO (`atmo`). The full table of sources is [below](#the-shelves).

New here? The [Quickstart]({{ '/quickstart/' | relative_url }}) sets up the library in minutes.

## Examples

{% include desk_examples/turkic.md %}

## The desk's instruments

No desk-specific instruments curated yet — the generic surfaces below apply.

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

## The shelves

A source wears every desk it serves — these sixteen answer this desk. Holdings are read live from the catalog and dated; a shelf with nothing synced yet says so.

| Source | Name | Holds | License | Holdings <span title="read live from the catalog">(as of 2 January 2027)</span> |
|---|---|---|---|---|
| `atmo` | ATMO — Annotated Turki Manuscripts from the Jarring Collection Online | texts | attribution | 15 docs / 4,934 passages |
| `belgu` | Belgü | texts | nc | 573 docs / 4,857 passages |
| `makhzan` | OpenITI MAKHZAN | texts | nc | 30 docs / 3,762 passages |
| `middle-turkic` | A database of Middle Turkic documents | texts | attribution | 14 docs / 6,931 passages |
| `ottoman-ocr` | OttomanOCR-search | texts | nc | 59 docs / 7,470 passages |
| `robbeetstriangulation` | Robbeets et al. 2021 Transeurasian basic-vocabulary cognate sets | dictionary | attribution | 3,173 entries |
| `savelyevturkic` | Savelyev & Robbeets 2020 Turkic basic-vocabulary cognate sets | dictionary | attribution | 905 entries |
| `tr-wikisource` | Turkish Wikisource | texts | attribution | 3 docs / 214 passages |
| `turkic-pd` | PD Turkic reference shelf | texts | open | 4 docs / 2,069 passages |
| `ud` | Universal Dependencies treebanks | treebank | nc | 143 docs / 430,465 passages |
| `westoldturkic` | West Old Turkic — Turkic loanwords in Hungarian (Róna-Tas & Berta 2011, CLDF) | dictionary | attribution | 480 entries |
| `wiktionary-ota` | Wiktionary Ottoman Turkish | dictionary | attribution | 10,016 entries |
| `wiktionary-recon` | Wiktionary reconstructions + attested Celtic, Italic, Etruscan, Old Japanese and Chinese | dictionary | attribution | 376,415 entries |
| `wiktionary-trk-oat` | Wiktionary Old Anatolian Turkish | dictionary | attribution | 607 entries |
| `wiktionary-trk-pro` | Wiktionary Proto-Turkic | dictionary | attribution | 1,151 entries |
| `wilkens-oui` | Wilkens | dictionary | attribution | 49,619 entries |

**Languages on this desk** <span title="read live from the catalog">(live doc-or-entry counts as of 2 January 2027)</span>: `oui` 50,065 · `ota` 10,110 · `tut` 3,173 · `trk` 1,385 · `trk-pro` 1,151 · `otk` 1,047 · `chg` 614 · `trk-oat` 607 · `lat` 15 · `kdr` 12 … and 3 more (`nabu axis turkic` lists all).

**Carried in by multilingual packs** (`ud`, `wiktionary-recon` — whole-source members whose other languages ride along, as of 2 January 2027): `zho` 327,296 · `xcl` 8,544 · `sga` 6,691 · `gem-pro` 5,749 · `gmw-pro` 5,578 … and 56 more (`nabu axis turkic` lists all).

---

One of the [32 research desks]({{ '/axis/' | relative_url }}); the flat shelf map is [The Library]({{ '/library/' | relative_url }}) and the reasoning is [docs/axes.md](https://github.com/arvicco/nabu/blob/main/docs/axes.md).
