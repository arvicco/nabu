---
title: "Baltic — The Balticist"
permalink: /axis/baltic/
description: >-
  The Balticist's desk: its shelves, instruments, CLI recipes and terminal setup.
---

> The Balticist — the Lutheran-print littoral, Mancelius' Latvian to Agricola's Finnish.

The early vernaculars of the eastern Baltic shore, where the Reformation and the Counter-Reformation first put Baltic and Finnic languages into print: SENIE's Old Latvian (1507–1800 — the catechisms, Mancelius, Glück's Bible, the manuscript dictionaries), with the Old Literary Finnish and the Old Lithuanian, Old Prussian and Old Estonian shelves joining as their packets land.

**Main holdings** <span title="read live from the catalog">(largest first, as of 1 January 2027)</span>: ERAB (`erab`) · SKVR (`skvr`) · GiellaLT dictionaries (`giellalt-dicts`) · DIGAR corpus of freely usable publications (`digar-corpora`) · VNSK (`vnsk`). The full table of sources is [below](#the-shelves).

New here? The [Quickstart]({{ '/quickstart/' | relative_url }}) sets up the library in minutes.

## The desk's instruments

No desk-specific instruments curated yet — the generic surfaces below apply.

## Working the baltic desk

The generic desk surfaces — every desk answers to these, in working
order (enable once, sync, then query):

```
nabu enable baltic               # first time: put this desk's shelves in this box's profile
nabu sync baltic                 # fetch/refresh the desk's enabled members
nabu list --axis baltic          # the shelf census, this desk only
nabu axis baltic                 # the desk card: members, holdings, gold coverage
nabu search WORD --axis baltic   # a query scoped to this desk's shelves
```

## The shelves

A source wears every desk it serves — these nineteen answer this desk. Holdings are read live from the catalog and dated; a shelf with nothing synced yet says so.

| Source | Name | Holds | License | Holdings <span title="read live from the catalog">(as of 1 January 2027)</span> |
|---|---|---|---|---|
| `agricola` | The Morpho-Syntactic Database of Mikael Agricola's Works | texts | research_private | 73 docs / 24,834 passages |
| `digar-corpora` | DIGAR corpus of freely usable publications | texts | attribution | 2,877 docs / 580,254 passages |
| `erab` | ERAB — Eesti regilaulude andmebaas (the Estonian runosong database) | texts | research_private | 108,966 docs / 2,074,676 passages |
| `giellalt-dicts` | GiellaLT dictionaries | dictionary | attribution | 691,865 entries |
| `liv4ever` | liv4ever — the Livonian parallel corpus (tartuNLP) | texts | nc | 22 docs / 57,716 passages |
| `senie` | SENIE — the Corpus of Early Written Latvian (AiLab IMCS UL / Latvian Language Institute, University of Latvia) | texts | attribution | 183 docs / 48,995 passages |
| `skvr` | SKVR — Suomen Kansan Vanhat Runot (the Old Poems of the Finnish People) | texts | attribution | 89,014 docs / 1,416,734 passages |
| `tartu-livonian` | Tartu Ülikooli liivi keele korpus | texts | attribution | 201 docs / 6,374 passages |
| `vakk` | VAKK — Vana kirjakeele korpus, the Corpus of Old Written Estonian (University of Tartu) | texts | nc | 3,052 docs / 148,875 passages |
| `vks` | VKS — Vanhan kirjasuomen korpus, the Corpus of Old Literary Finnish (Kotus, via Kielipankki Korp) | texts | attribution | 134 docs / 73,404 passages |
| `vnsk` | VNSK — Varhaisnykysuomen korpus, the Corpus of Early Modern Finnish (Kotus, via Kielipankki Korp) | texts | attribution | 783 docs / 376,079 passages |
| `wiktionary-et` | Wiktionary Estonian | dictionary | attribution | 13,549 entries |
| `wiktionary-izh` | Wiktionary Ingrian | dictionary | attribution | 9,187 entries |
| `wiktionary-krl` | Wiktionary Karelian | dictionary | attribution | 1,171 entries |
| `wiktionary-lud` | Wiktionary Ludian | dictionary | attribution | 663 entries |
| `wiktionary-olo` | Wiktionary Livvi | dictionary | attribution | 615 entries |
| `wiktionary-vep` | Wiktionary Veps | dictionary | attribution | 2,228 entries |
| `wiktionary-vot` | Wiktionary Votic | dictionary | attribution | 3,588 entries |
| `wiktionary-vro` | Wiktionary Võro | dictionary | attribution | 614 entries |

Private research materials are not listed.

**Languages on this desk** <span title="read live from the catalog">(live doc-or-entry counts as of 1 January 2027)</span>: `sme` 121,274 · `et` 100,524 · `rus` 98,788 · `fi` 63,707 · `fin` 62,006 · `nob` 58,670 · `mdf` 45,551 · `kpv` 39,503 · `mhr` 37,182 · `sms` 32,449 … and 24 more (`nabu axis baltic` lists all).

---

One of the [32 research desks]({{ '/axis/' | relative_url }}); the flat shelf map is [The Library]({{ '/library/' | relative_url }}) and the reasoning is [docs/axes.md](https://github.com/arvicco/nabu/blob/main/docs/axes.md).
