---
title: "Uralic — The Uralicist"
permalink: /axis/uralic/
description: >-
  The Uralicist's desk: its shelves, instruments, CLI recipes and terminal setup.
---

> The Uralicist — the Old Hungarian codices and Agricola's Finnish to the Samoyed field notebooks, one family across nine branches.

The Uralic family whole, Finnic and Saami to Hungarian, Mordvin, Permic, Ob-Ugric and Samoyedic. It opens on the held Finnic shelves (VKS's Old Literary Finnish of 1543–1810, VAKK's Old Written Estonian, the Estonian books of DIGAR in uncorrected OCR, the Estonian Wiktionary) and the comparative layer (UraLex's basic-vocabulary cognate sets; the Proto-Uralic, Proto-Finnic and Proto-Saami Wiktionary shelves; the West Old Turkic loans into Hungarian). The Old Hungarian codices, the Finnic folk poetry, the small Finnic languages, the Saami, Mordvin, Permic, Mari, Ob-Ugric and Samoyedic corpora and the Uralic treebanks join as their packets land. Where a language has little written history, modern fieldwork documentation is in scope, its recording period stated.

New here? The [Quickstart]({{ '/quickstart/' | relative_url }}) sets up the library in minutes.

## The shelves

A source wears every desk it serves — these nine answer this desk. Holdings are read live from the catalog and dated; a shelf with nothing synced yet says so.

| Source | Holds | License | Status | Holdings <span title="read live from the catalog">(as of 23 December 2026)</span> |
|---|---|---|---|---|
| `digar-corpora` | texts | attribution | wired · manual | 2,877 docs / 580,254 passages |
| `uralex` | dictionary | attribution | wired · manual | 3,792 entries |
| `vakk` | texts | nc | wired · manual | 3,052 docs / 148,875 passages |
| `vks` | texts | attribution | wired · manual | 134 docs / 73,404 passages |
| `westoldturkic` | dictionary | attribution | wired · manual | 480 entries |
| `wiktionary-et` | dictionary | attribution | wired · manual | 13,549 entries |
| `wiktionary-smi-pro` | dictionary | attribution | wired · manual | 1,839 entries |
| `wiktionary-urj-fin-pro` | dictionary | attribution | wired · manual | 3,188 entries |
| `wiktionary-urj-pro` | dictionary | attribution | wired · manual | 672 entries |

**Languages on this desk** <span title="read live from the catalog">(live doc-or-entry counts as of 23 December 2026)</span>: `et` 19,478 · `urj` 3,792 · `urj-fin-pro` 3,188 · `smi-pro` 1,839 · `urj-pro` 672 · `trk` 480 · `fi` 134.

## The desk's instruments

No desk-specific instruments curated yet — the generic surfaces above apply.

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

---

One of the [32 research desks]({{ '/axis/' | relative_url }}); the flat shelf map is [The Library]({{ '/library/' | relative_url }}) and the reasoning is [docs/axes.md](https://github.com/arvicco/nabu/blob/main/docs/axes.md).
