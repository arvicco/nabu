---
title: "Tibetan — The Tibetologist"
permalink: /axis/tibetan/
description: >-
  The Tibetologist's desk: its shelves, instruments, CLI recipes and terminal setup.
---

> The Tibetologist — the Land of Snows from Dunhuang documents to the complete Derge canon.

The Tibetan desk opens with the canon whole: the Public-Domain Digital Derge Kangyur and Tengyur (Esukhia's exact-representation of the woodblocks, Toh numbers as the crosswalk key), 84000's English translation layer, OTDO's Old Tibetan documents, and the gold-annotation lane (SOAS POS, the Annals and Chronicle); the lexicon shelves join as their packets land.

The desk opens with the complete canon: the **Digital Derge Kangyur**
(103 volumes, Toh 1–1108) and **Tengyur** (213 volumes, Toh 1109–4569)
— Esukhia's Public-Domain exact-representation of the Derge woodblocks,
carved mistakes and archaic spellings preserved, every passage cited by
folio and line. Tohoku numbers are the documents' names
(`urn:nabu:derge-kangyur:toh846`), the crosswalk key shared with 84000,
rKTs and the catalog literature.

**Main holdings** <span title="read live from the catalog">(largest first, as of 25 December 2026)</span>: MITRA-parallel (`mitra-parallel`) · rKTs Kanjur e-texts: the Lhasa and Lithang Kanjur (Resources for Kanjur and Tanjur Studies, Vienna) (`rkts-kanjur`) · Digital Derge Tengyur (Esukhia/Barom Theksum Choling faithful copy of the Derge edition) (`derge-tengyur`) · Digital Derge Kangyur (Esukhia/Barom proofreading of the UVA-SOAS 2013 eKangyur) (`derge-kangyur`) · Monlam Tibetan headword lists (MonlamIT/Tibetan-Lexicon) (`monlam-lexicon`). The full table of sources is [below](#the-shelves).

New here? The [Quickstart]({{ '/quickstart/' | relative_url }}) sets up the library in minutes.

## Examples

{% include desk_examples/tibetan.md %}

## The desk's instruments

- **The Toh crosswalk:** every text is its Tohoku number (`toh1`,
  `toh1-1` subindexes, `toh846a` Tohoku-gap texts) — the join key for
  translations, catalogs and parallel corpora as they land.
- **Exact-representation reading:** the woodblocks' own readings stay
  in the text; the proofreaders' `(error,correction)` suggestions,
  archaic/modern pairs and error candidates ride each passage's
  apparatus annotations.
- Syllables, not words: tsheg-delimited text is stored verbatim — word
  segmentation is enrichment-land, not parse.

## Working the tibetan desk

The generic desk surfaces — every desk answers to these, in working
order (enable once, sync, then query):

```
nabu enable tibetan               # first time: put this desk's shelves in this box's profile
nabu sync tibetan                 # fetch/refresh the desk's enabled members
nabu list --axis tibetan          # the shelf census, this desk only
nabu axis tibetan                 # the desk card: members, holdings, gold coverage
nabu search WORD --axis tibetan   # a query scoped to this desk's shelves
```

## The shelves

A source wears every desk it serves — these twenty-one answer this desk. Holdings are read live from the catalog and dated; a shelf with nothing synced yet says so.

| Source | Holds | License | Holdings <span title="read live from the catalog">(as of 25 December 2026)</span> |
|---|---|---|---|
| `actib` | feature module | attribution | segmented-Tibetan anchor layer, republished through nabu-data |
| `bdrc-transcriptions` | texts | open | 1,160 docs / 99,571 passages |
| `bialek-annals` | texts | attribution | 1 docs / 307 passages |
| `classical-tibetan` | texts | attribution | 8 docs / 36,213 passages |
| `derge-kangyur` | texts | open | 1,198 docs / 458,972 passages |
| `derge-tengyur` | texts | open | 3,362 docs / 890,184 passages |
| `e84000` | texts | nc | 388 docs / 124,223 passages / 56,794 entries |
| `hill-verb-stems` | dictionary | attribution | 1,910 entries |
| `jaschke-1881` | texts | open | 696 docs |
| `lotsawa-house` | texts | nc | 6,388 docs / 413,067 passages |
| `mitra-parallel` | texts | nc | 16,172 docs / 3,381,310 passages |
| `monlam-lexicon` | dictionary | attribution | 449,829 entries |
| `mvp` | dictionary | open | 9,379 entries |
| `nabu-data` | feature module | attribution | the library's own published datasets, read back (form-to-lemma tables) |
| `old-tibetan` | texts | attribution | 3 docs / 2,669 passages |
| `otdo` | texts | attribution | 413 docs / 13,593 passages |
| `polyglotta-tlb` | texts | attribution | 238 docs / 134,739 passages |
| `rkts-kanjur` | texts | attribution | 1,914 docs / 1,182,652 passages |
| `soas-tibetan` | texts | attribution | 4 docs / 991 passages |
| `tibetan-verbs` | dictionary | open | 2,491 entries |
| `wiktionary-bo` | dictionary | attribution | 3,651 entries |

**Languages on this desk** <span title="read live from the catalog">(live doc-or-entry counts as of 25 December 2026)</span>: `bod` 455,971 · `xct` 74,684 · `san` 13,206 · `lzh` 6,443 · `eng` 3,058 · `otb` 411 · `en` 388 · `xct-Latn` 90 · `san-Latn` 59 · `xzh` 5 … and 2 more (`nabu axis tibetan` lists all).

**Carried in by multilingual packs** (`lotsawa-house` — whole-source members whose other languages ride along, as of 25 December 2026): `fra` 624 · `spa` 333 · `deu` 277 · `cmn` 196 · `por` 142 … and 2 more (`nabu axis tibetan` lists all).

## Terminal setup

- **Tibetan script (xct):** dbu-can needs stacked-consonant rendering —
  install `font-noto-serif-tibetan` (or Noto Sans Tibetan) and let the
  terminal take its non-ASCII slot from it. Text is stored decomposed
  (NFD ≡ NFC for Tibetan); no special handling needed beyond the font.

The full guidance, per script, is on the [display page](https://github.com/arvicco/nabu/blob/main/docs/display.md).

---

One of the [32 research desks]({{ '/axis/' | relative_url }}); the flat shelf map is [The Library]({{ '/library/' | relative_url }}) and the reasoning is [docs/axes.md](https://github.com/arvicco/nabu/blob/main/docs/axes.md).
