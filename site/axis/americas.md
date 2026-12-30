---
title: "Americas — The Americanist"
permalink: /axis/americas/
description: >-
  The Americanist's desk: its shelves, instruments, CLI recipes and terminal setup.
---

> The Americanist — the colonial record of the indigenous Americas, Zapotec testaments to the Andean chronicle.

The indigenous-Americas lane, colonial-era first: Ticha's Valley Zapotec TEI (Córdova's 1578 Arte, Agüero's 1666 Miscelaneo, the testaments and their period Spanish translations), the Royal Danish Library's Guaman Poma Nueva corónica (Spanish with Quechua and Aymara passages), and the UD Tupinambá and Old Guaraní treebanks of the Jesuit grammars and catechisms — the modern UD treebanks of American languages deliberately out.

**Main holdings** <span title="read live from the catalog">(largest first, as of 29 December 2026)</span>: LANGAS (`langas`) · Guaman Poma, Nueva corónica y buen gobierno (`guaman-poma`) · Wiktionary Classical Nahuatl (`wiktionary-nci`) · NorthPeruLex (`northperulex`) · A Preliminary Mayan Etymological Dictionary (`kaufman-pmed`). The full table of sources is [below](#the-shelves).

New here? The [Quickstart]({{ '/quickstart/' | relative_url }}) sets up the library in minutes.

## The desk's instruments

No desk-specific instruments curated yet — the generic surfaces below apply.

## Working the americas desk

The generic desk surfaces — every desk answers to these, in working
order (enable once, sync, then query):

```
nabu enable americas               # first time: put this desk's shelves in this box's profile
nabu sync americas                 # fetch/refresh the desk's enabled members
nabu list --axis americas          # the shelf census, this desk only
nabu axis americas                 # the desk card: members, holdings, gold coverage
nabu search WORD --axis americas   # a query scoped to this desk's shelves
```

## The shelves

A source wears every desk it serves — these twenty answer this desk. Holdings are read live from the catalog and dated; a shelf with nothing synced yet says so.

| Source | Name | Holds | License | Holdings <span title="read live from the catalog">(as of 29 December 2026)</span> |
|---|---|---|---|---|
| `brinton` | Brinton's Library of Aboriginal American Literature | texts | open | 110 docs / 2,067 passages |
| `cherokee-nt` | The Cherokee New Testament | texts | open | not yet synchronized |
| `guaman-poma` | Guaman Poma, Nueva corónica y buen gobierno | texts | open | 1,189 docs / 5,911 passages |
| `kaufman-pmed` | A Preliminary Mayan Etymological Dictionary | dictionary | attribution | 3,034 entries |
| `langas` | LANGAS — Lenguas generales de América del Sur: colonial Quechua, Guaraní and Tupi (CNRS) | texts | nc | 116 docs / 43,413 passages |
| `northperulex` | NorthPeruLex — lexical data for the languages of northern Peru (lexibank/northperulex CLDF v1.1) | dictionary | attribution | 3,660 entries |
| `popolwuj` | Popol Wuj — the K'iche' text and Ximénez's Spanish (Multepal TEI of Newberry Ayer MS 1515) | texts | attribution | 2 docs / 293 passages |
| `ticha` | Ticha — colonial Valley Zapotec texts in TEI (Haverford College) | texts | attribution | 93 docs / 1,103 passages |
| `ud` | Universal Dependencies treebanks | treebank | nc | 143 docs / 430,465 passages |
| `wiktionary-alg-pro` | Wiktionary Proto-Algonquian | dictionary | attribution | 309 entries |
| `wiktionary-arn` | Wiktionary Mapudungun | dictionary | attribution | 912 entries |
| `wiktionary-ath-pro` | Wiktionary Proto-Athabaskan | dictionary | attribution | 308 entries |
| `wiktionary-hai` | Wiktionary Haida | dictionary | attribution | 204 entries |
| `wiktionary-iro-nor-pro` | Wiktionary Proto-North Iroquoian | dictionary | attribution | not yet synchronized |
| `wiktionary-nai-mus-pro` | Wiktionary Proto-Muskogean | dictionary | attribution | 204 entries |
| `wiktionary-nci` | Wiktionary Classical Nahuatl | dictionary | attribution | 4,697 entries |
| `wiktionary-omq-mxt-pro` | Wiktionary Proto-Mixtec | dictionary | attribution | 245 entries |
| `wiktionary-qwc` | Wiktionary Classical Quechua | dictionary | attribution | 10 entries |
| `wiktionary-tpw` | Wiktionary Old Tupi | dictionary | attribution | 1,563 entries |
| `wiktionary-tup-gua-pro` | Wiktionary Proto-Tupi-Guarani | dictionary | attribution | 191 entries |

**Languages on this desk** <span title="read live from the catalog">(live doc-or-entry counts as of 29 December 2026)</span>: `nci` 4,744 · `sai` 3,660 · `myn` 3,034 · `tpw` 1,563 · `spa` 1,281 · `arn` 912 · `alg-pro` 309 · `ath-pro` 308 · `omq-mxt-pro` 245 · `hai` 204 … and 11 more (`nabu axis americas` lists all).

**Carried in by multilingual packs** (`ud` — whole-source members whose other languages ride along, as of 29 December 2026): `lat` 14 · `grc` 9 · `orv` 9 · `fi` 8 · `et` 6 … and 41 more (`nabu axis americas` lists all).

---

One of the [32 research desks]({{ '/axis/' | relative_url }}); the flat shelf map is [The Library]({{ '/library/' | relative_url }}) and the reasoning is [docs/axes.md](https://github.com/arvicco/nabu/blob/main/docs/axes.md).
