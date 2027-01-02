---
title: "Uralic — The Uralicist"
permalink: /axis/uralic/
description: >-
  The Uralicist's desk: its shelves, instruments, CLI recipes and terminal setup.
---

> The Uralicist — the Old Hungarian codices and Agricola's Finnish to the Samoyed field notebooks, one family across nine branches.

The Uralic family whole, Finnic and Saami to Hungarian, Mordvin, Permic, Ob-Ugric and Samoyedic. It holds the Old Hungarian codices (the Old Hungarian Concordance and the Ómagyar Korpusz), Old Literary Finnish (VKS, 1543–1810; Agricola's works; the Finnish of 1810–1880), VAKK's Old Written Estonian and the Estonian books of DIGAR in uncorrected OCR; the Finnic folk poetry (SKVR's Finnish and Karelian runosongs, ERAB's Estonian runosongs); Livonian and the GiellaLT corpora and dictionaries of the Saami, Finnic, Permic, Mari and Mordvin languages; Paasonen's Mordvin texts, the Erzya folk poetry and the Erzya New Testament of 1821; the Budapest old fieldwork texts in Udmurt, Khanty and Nenets; the INEL corpora of Kamas, Enets, Nganasan, Nenets and Selkup; the Uralic Universal Dependencies treebanks and Wiktionary shelves; and the comparative layer (UraLex's basic-vocabulary cognate sets; the Proto-Uralic, Proto-Finnic and Proto-Saami Wiktionary shelves; the West Old Turkic loans into Hungarian). Where a language has little written history, modern fieldwork documentation is in scope, its recording period stated.

**Main holdings** <span title="read live from the catalog">(largest first, as of 2 January 2027)</span>: ERAB (`erab`) · SKVR (`skvr`) · GiellaLT corpora (`giellalt-corpus`) · GiellaLT dictionaries (`giellalt-dicts`) · DIGAR corpus of freely usable publications (`digar-corpora`). The full table of sources is [below](#the-shelves).

New here? The [Quickstart]({{ '/quickstart/' | relative_url }}) sets up the library in minutes.

## Examples

{% include desk_examples/uralic.md %}

## The desk's instruments

No desk-specific instruments curated yet — the generic surfaces below apply.

## Working the uralic desk

The generic desk surfaces — every desk answers to these, in working
order (enable once, sync, then query):

```
nabu enable uralic               # first time: put this desk's shelves in this box's profile
nabu sync uralic                 # fetch/refresh the desk's enabled members
nabu list --axis uralic          # the shelf census, this desk only
nabu axis uralic                 # the desk card: members, holdings, gold coverage
nabu search WORD --axis uralic   # a query scoped to this desk's shelves
```

## The shelves

A source wears every desk it serves — these 61 answer this desk. Holdings are read live from the catalog and dated; a shelf with nothing synced yet says so.

| Source | Name | Holds | License | Holdings <span title="read live from the catalog">(as of 2 January 2027)</span> |
|---|---|---|---|---|
| `agricola` | The Morpho-Syntactic Database of Mikael Agricola's Works | texts | research_private | 73 docs / 24,834 passages |
| `digar-corpora` | DIGAR corpus of freely usable publications | texts | attribution | 2,877 docs / 580,254 passages |
| `erab` | ERAB — Eesti regilaulude andmebaas (the Estonian runosong database) | texts | research_private | 108,966 docs / 2,074,676 passages |
| `erzya-nt-1821` | Erzya New Testament 1821–1827 | texts | attribution | 28 docs / 7,177 passages |
| `giellalt-corpus` | GiellaLT corpora | texts | attribution | 23,213 docs / 1,395,421 passages |
| `giellalt-dicts` | GiellaLT dictionaries | dictionary | attribution | 691,865 entries |
| `hgds` | HGDS — the Old Hungarian codices (Hungarian Generative Diachronic Syntax, via HistCorp) | texts | attribution | 47 docs / 301,647 passages |
| `inel-enets` | INEL Enets Corpus | texts | nc | 678 docs / 54,133 passages |
| `inel-kamas` | INEL Kamas Corpus | texts | nc | 154 docs / 13,769 passages |
| `inel-nenets` | INEL Nenets Corpus | texts | nc | 136 docs / 10,254 passages |
| `inel-nganasan` | INEL Nganasan Corpus | texts | nc | 236 docs / 34,872 passages |
| `inel-selkup` | INEL Selkup Corpus | texts | nc | 352 docs / 14,506 passages |
| `liv4ever` | liv4ever — the Livonian parallel corpus (tartuNLP) | texts | nc | 22 docs / 57,716 passages |
| `mordvin-folk-poetry` | Mordwinische Volksdichtung I–VIII | texts | nc | 163 docs / 16,953 passages |
| `nytud-uralic` | Uralic old texts of the Budapest Research Institute for Linguistics | texts | research_private | 40 docs / 2,443 passages |
| `omagyar` | Ómagyar korpusz | texts | attribution | 434 docs / 48,304 passages |
| `paasonen-mw` | H. Paasonens Mordwinisches Wörterbuch | dictionary | attribution | 44,101 entries |
| `skvr` | SKVR — Suomen Kansan Vanhat Runot (the Old Poems of the Finnish People) | texts | attribution | 89,014 docs / 1,416,734 passages |
| `tartu-livonian` | Tartu Ülikooli liivi keele korpus | texts | attribution | 201 docs / 6,374 passages |
| `ud` | Universal Dependencies treebanks | treebank | nc | 143 docs / 430,465 passages |
| `uralex` | UraLex — Uralic basic vocabulary with cognate and loanword information (lexibank/uralex CLDF v2.0) | dictionary | attribution | 3,792 entries |
| `vakk` | VAKK — Vana kirjakeele korpus, the Corpus of Old Written Estonian (University of Tartu) | texts | nc | 3,052 docs / 148,875 passages |
| `vks` | VKS — Vanhan kirjasuomen korpus, the Corpus of Old Literary Finnish (Kotus, via Kielipankki Korp) | texts | attribution | 134 docs / 73,404 passages |
| `vnsk` | VNSK — Varhaisnykysuomen korpus, the Corpus of Early Modern Finnish (Kotus, via Kielipankki Korp) | texts | attribution | 783 docs / 376,079 passages |
| `westoldturkic` | West Old Turkic — Turkic loanwords in Hungarian (Róna-Tas & Berta 2011, CLDF) | dictionary | attribution | 480 entries |
| `wiktionary-chm-pro` | Wiktionary Proto-Mari | dictionary | attribution | 99 entries |
| `wiktionary-et` | Wiktionary Estonian | dictionary | attribution | 13,549 entries |
| `wiktionary-hu` | Wiktionary Hungarian | dictionary | attribution | 41,759 entries |
| `wiktionary-izh` | Wiktionary Ingrian | dictionary | attribution | 9,187 entries |
| `wiktionary-kca-pro` | Wiktionary Proto-Khanty | dictionary | attribution | 126 entries |
| `wiktionary-koi` | Wiktionary Komi-Permyak | dictionary | attribution | 345 entries |
| `wiktionary-kpv` | Wiktionary Komi-Zyrian | dictionary | attribution | 1,162 entries |
| `wiktionary-krl` | Wiktionary Karelian | dictionary | attribution | 1,171 entries |
| `wiktionary-lud` | Wiktionary Ludian | dictionary | attribution | 663 entries |
| `wiktionary-mdf` | Wiktionary Moksha | dictionary | attribution | 2,566 entries |
| `wiktionary-mhr` | Wiktionary Eastern Mari | dictionary | attribution | 1,409 entries |
| `wiktionary-mns-cen` | Wiktionary Central Mansi | dictionary | attribution | 278 entries |
| `wiktionary-mns-nor` | Wiktionary Northern Mansi | dictionary | attribution | 1,153 entries |
| `wiktionary-mns-pro` | Wiktionary Proto-Mansi | dictionary | attribution | 99 entries |
| `wiktionary-mrj` | Wiktionary Western Mari | dictionary | attribution | 189 entries |
| `wiktionary-myv` | Wiktionary Erzya | dictionary | attribution | 1,071 entries |
| `wiktionary-nio` | Wiktionary Nganasan | dictionary | attribution | 103 entries |
| `wiktionary-olo` | Wiktionary Livvi | dictionary | attribution | 615 entries |
| `wiktionary-se` | Wiktionary Northern Sami | dictionary | attribution | 5,884 entries |
| `wiktionary-sel-pro` | Wiktionary Proto-Selkup | dictionary | attribution | 20 entries |
| `wiktionary-sjd` | Wiktionary Kildin Sami | dictionary | attribution | 1,549 entries |
| `wiktionary-sje` | Wiktionary Pite Sami | dictionary | attribution | 531 entries |
| `wiktionary-sju` | Wiktionary Ume Sami | dictionary | attribution | 191 entries |
| `wiktionary-sma` | Wiktionary Southern Sami | dictionary | attribution | 263 entries |
| `wiktionary-smi-pro` | Wiktionary Proto-Sami | dictionary | attribution | 1,839 entries |
| `wiktionary-smj` | Wiktionary Lule Sami | dictionary | attribution | 970 entries |
| `wiktionary-smn` | Wiktionary Inari Sami | dictionary | attribution | 595 entries |
| `wiktionary-sms` | Wiktionary Skolt Sami | dictionary | attribution | 635 entries |
| `wiktionary-udm` | Wiktionary Udmurt | dictionary | attribution | 1,421 entries |
| `wiktionary-urj-fin-pro` | Wiktionary Proto-Finnic | dictionary | attribution | 3,188 entries |
| `wiktionary-urj-mdv-pro` | Wiktionary Proto-Mordvinic | dictionary | attribution | 81 entries |
| `wiktionary-urj-pro` | Wiktionary Proto-Uralic | dictionary | attribution | 672 entries |
| `wiktionary-vep` | Wiktionary Veps | dictionary | attribution | 2,228 entries |
| `wiktionary-vot` | Wiktionary Votic | dictionary | attribution | 3,588 entries |
| `wiktionary-vro` | Wiktionary Võro | dictionary | attribution | 614 entries |
| `wiktionary-yrk-tun` | Wiktionary Tundra Nenets | dictionary | attribution | 520 entries |

**Languages on this desk** <span title="read live from the catalog">(live doc-or-entry counts as of 2 January 2027)</span>: `sme` 141,425 · `et` 100,530 · `rus` 98,788 · `mdf` 67,986 · `fi` 63,715 · `fin` 62,006 · `nob` 58,670 · `hun` 47,030 · `myv` 41,798 · `kpv` 40,668 … and 48 more (`nabu axis uralic` lists all).

**Carried in by multilingual packs** (`ud` — whole-source members whose other languages ride along, as of 2 January 2027): `lat` 14 · `grc` 9 · `orv` 9 · `pro` 6 · `oge` 5 … and 30 more (`nabu axis uralic` lists all).

---

One of the [32 research desks]({{ '/axis/' | relative_url }}); the flat shelf map is [The Library]({{ '/library/' | relative_url }}) and the reasoning is [docs/axes.md](https://github.com/arvicco/nabu/blob/main/docs/axes.md).
