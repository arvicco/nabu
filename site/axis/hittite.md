---
title: "Hittite — The Hittitologist"
permalink: /axis/hittite/
description: >-
  The Hittitologist's desk: its shelves, instruments, CLI recipes and terminal setup.
---

> The Hittitologist — Anatolia in cuneiform, KBo and KUB by tablet and line.

The Hittite desk: TLHdig's tablet corpus (dual-tagged cuneiform by ruling — its lines also carry Akkadian, Sumerian, Luwian, Hattic, Hurrian), the glossed Hittite texts, the UD Hittite treebank, and ACLT's Hieroglyphic Luwian inscriptions.

**Main holdings** <span title="read live from the catalog">(largest first, as of 2 January 2027)</span>: TLHdig (`tlhdig`) · Glossed Hittite Texts with German Translation (`hittite-glossed`) · ACLT (`aclt`) · Wiktionary Hittite (`wiktionary-hit`) · Wiktionary Luwian (`wiktionary-xlu`). The full table of sources is [below](#the-shelves).

New here? The [Quickstart]({{ '/quickstart/' | relative_url }}) sets up the library in minutes.

## Examples

{% include desk_examples/hittite.md %}

## The desk's instruments

- **The Hittite desk:** TLHdig's tablet corpus (KBo and KUB by tablet and
  line — dual-tagged cuneiform, its lines also carrying Akkadian, Sumerian,
  Luwian, Hattic and Hurrian) and the UD Hittite treebank (gold `hit`).
- The dictionary shelf is registered and awaits its first sync: the
  Wiktionary Hittite kaikki extract (sense glosses by cuneiform headword,
  hit→akk borrowing chains). No alignment work rides this desk yet.

## Working the hittite desk

The generic desk surfaces — every desk answers to these, in working
order (enable once, sync, then query):

```
nabu enable hittite               # first time: put this desk's shelves in this box's profile
nabu sync hittite                 # fetch/refresh the desk's enabled members
nabu list --axis hittite          # the shelf census, this desk only
nabu axis hittite                 # the desk card: members, holdings, gold coverage
nabu search WORD --axis hittite   # a query scoped to this desk's shelves
```

This desk's own surfaces:

```
nabu search --lemma kuiš --lang hit --axis hittite  # the gold UD Hittite morphology (kuiš "who", clause by clause)
nabu show --random --source tlhdig    # pull a random tablet manuscript off the Hittite shelf
nabu search ḫatti --axis hittite      # a query across TLHdig and the treebank — Ḫatti on the tablets
```


## Ask your model

With the [MCP server]({{ '/tools/#ask-your-model' | relative_url }}) connected, this desk answers conversational research questions. Each example ran live against this library:

- **“Find nepišaš — 'of heaven' — in the tablets.”** → `nabu_search "ne-pi-ša-aš" (lang: hit)` — Mythological fragments (KBo 26.91, KBo 26.120) with damage brackets preserved. The desk's lesson: TLHdig stores the syllabified transliteration, so type it hyphenated — the diacritic fold maps pí to pi for you.

## The shelves

A source wears every desk it serves — these thirteen answer this desk. Holdings are read live from the catalog and dated; a shelf with nothing synced yet says so.

| Source | Name | Holds | License | Holdings <span title="read live from the catalog">(as of 2 January 2027)</span> |
|---|---|---|---|---|
| `aclt` | ACLT — Annotated Corpus of Luwian Texts (Yakubovich) | texts | research_private | 266 docs / 2,682 passages |
| `hattic-slots` | Hattic slots of hattic-semitic | dictionary | attribution | 24 entries |
| `hetkonk` | Konkordanz der hethitischen Keilschrifttafeln | feature module | attribution | catalogue of Hittite tablets — script dates and findspots |
| `hittite-glossed` | Glossed Hittite Texts with German Translation | texts | open | 7,099 docs / 72,507 passages |
| `tlhdig` | TLHdig — Thesaurus Linguarum Hethaeorum digitalis (Beta 0.4, Zenodo 24373727) | tablets | attribution | 25,287 docs / 433,762 passages |
| `ud` | Universal Dependencies treebanks | treebank | nc | 143 docs / 430,465 passages |
| `wiktionary-hit` | Wiktionary Hittite | dictionary | attribution | 481 entries |
| `wiktionary-ine-ana-pro` | Wiktionary Proto-Anatolian | dictionary | attribution | 31 entries |
| `wiktionary-xcr` | Wiktionary Carian | dictionary | attribution | 57 entries |
| `wiktionary-xht` | Wiktionary Hattic | dictionary | attribution | 6 entries |
| `wiktionary-xlc` | Wiktionary Lycian | dictionary | attribution | 47 entries |
| `wiktionary-xld` | Wiktionary Lydian | dictionary | attribution | 51 entries |
| `wiktionary-xlu` | Wiktionary Luwian | dictionary | attribution | 85 entries |

**Languages on this desk** <span title="read live from the catalog">(live doc-or-entry counts as of 2 January 2027)</span>: `hit` 30,472 · `akk` 980 · `xhu` 703 · `xht` 361 · `xlu` 295 · `hlu` 266 · `sux` 80 · `und` 64 · `xcr` 57 · `xld` 51 … and 3 more (`nabu axis hittite` lists all).

**Carried in by multilingual packs** (`ud` — whole-source members whose other languages ride along, as of 2 January 2027): `lat` 14 · `grc` 9 · `orv` 9 · `fi` 8 · `et` 6 … and 41 more (`nabu axis hittite` lists all).

## Terminal setup

- **TLHdig tablets** are stored in Latin transliteration, so no cuneiform
  font is needed. No RTL or CJK concerns. Note: TLHdig is not in the
  `--fuzzy` index — use plain `search --axis hittite`.

The full guidance, per script, is on the [display page](https://github.com/arvicco/nabu/blob/main/docs/display.md).

---

One of the [32 research desks]({{ '/axis/' | relative_url }}); the flat shelf map is [The Library]({{ '/library/' | relative_url }}) and the reasoning is [docs/axes.md](https://github.com/arvicco/nabu/blob/main/docs/axes.md).
