---
title: "Africa — The Africanist"
permalink: /axis/africa/
description: >-
  The Africanist's desk: its shelves, instruments, CLI recipes and terminal setup.
---

> The Africanist — Ajami manuscripts beyond the Nile–Ethiopia axis, Hausa praise poems to Wolof Murid verse.

Africa beyond the Egyptian and Ethiopic desks: the NEH Ajami collection's Hausa, Mandinka, Fula and Wolof manuscripts in romanized transcription, the public-domain reference shelf in archive.org's uncorrected OCR — Griffith's Old Nubian texts, the Swahili of Steere, Taylor, Büttner and Velten, Schön's and Robinson's Hausa, Hanoteau's Tuareg grammar and Kabyle poetry, Koelle's Vai — and the Old Nubian UD treebank, the medieval Nile kingdoms' language parsed word by word.

**Main holdings** <span title="read live from the catalog">(largest first, as of 31 December 2026)</span>: PD African-languages reference shelf (`africa-pd`) · African Ajami Library (`bu-ajami`) · Wiktionary Proto-Bantu (`wiktionary-bnt-pro`) · Wiktionary Old Nubian (`wiktionary-onw`) · Wiktionary Proto-Berber (`wiktionary-ber-pro`). The full table of sources is [below](#the-shelves).

New here? The [Quickstart]({{ '/quickstart/' | relative_url }}) sets up the library in minutes.

## The desk's instruments

No desk-specific instruments curated yet — the generic surfaces below apply.

## Working the africa desk

The generic desk surfaces — every desk answers to these, in working
order (enable once, sync, then query):

```
nabu enable africa               # first time: put this desk's shelves in this box's profile
nabu sync africa                 # fetch/refresh the desk's enabled members
nabu list --axis africa          # the shelf census, this desk only
nabu axis africa                 # the desk card: members, holdings, gold coverage
nabu search WORD --axis africa   # a query scoped to this desk's shelves
```

## The shelves

A source wears every desk it serves — these nine answer this desk. Holdings are read live from the catalog and dated; a shelf with nothing synced yet says so.

| Source | Name | Holds | License | Holdings <span title="read live from the catalog">(as of 31 December 2026)</span> |
|---|---|---|---|---|
| `africa-pd` | PD African-languages reference shelf | texts | open | 10 docs / 3,536 passages |
| `bu-ajami` | African Ajami Library | texts | nc | 80 docs / 705 passages |
| `old-nubian-ud` | Old Nubian UD Treebank | texts | nc | 1 docs / 124 passages |
| `wiktionary-alv-yrd-pro` | Wiktionary Proto-Yoruboid | dictionary | attribution | 105 entries |
| `wiktionary-ber-pro` | Wiktionary Proto-Berber | dictionary | attribution | 221 entries |
| `wiktionary-bnt-ngu-pro` | Wiktionary Proto-Nguni | dictionary | attribution | 114 entries |
| `wiktionary-bnt-pro` | Wiktionary Proto-Bantu | dictionary | attribution | 663 entries |
| `wiktionary-bnt-sab-pro` | Wiktionary Proto-Sabaki | dictionary | attribution | 207 entries |
| `wiktionary-onw` | Wiktionary Old Nubian | dictionary | attribution | 247 entries |

**Languages on this desk** <span title="read live from the catalog">(live doc-or-entry counts as of 31 December 2026)</span>: `bnt-pro` 663 · `onw` 248 · `ber-pro` 221 · `bnt-sab-pro` 207 · `bnt-ngu-pro` 114 · `alv-yrd-pro` 105 · `fuf` 20 · `ha` 20 · `mnk` 20 · `wo` 20 … and 4 more (`nabu axis africa` lists all).

---

One of the [32 research desks]({{ '/axis/' | relative_url }}); the flat shelf map is [The Library]({{ '/library/' | relative_url }}) and the reasoning is [docs/axes.md](https://github.com/arvicco/nabu/blob/main/docs/axes.md).
