---
title: "Buddhist — The Buddhologist"
permalink: /axis/buddhist/
description: >-
  The Buddhologist's desk: its shelves, instruments, CLI recipes and terminal setup.
---

> The Buddhologist — the dharma across the Pali, Sanskrit, Chinese and Tibetan canons.

Cross-cutting by design: SuttaCentral, CBETA, SARIT, and GRETIL whole — membership is whole-source, so GRETIL rides here although only part of its shelf is Buddhist — and the Derge Kangyur and Tengyur: the fourth canon leg.

New here? The [Quickstart]({{ '/quickstart/' | relative_url }}) sets up the library in minutes.

## The shelves

A source wears every desk it serves — these twenty-two answer this desk. Holdings are read live from the catalog and dated; a shelf with nothing synced yet says so.

| Source | Holds | License | Status | Holdings <span title="read live from the catalog">(as of 25 December 2026)</span> |
|---|---|---|---|---|
| `bdrc-transcriptions` | texts | open | wired · manual | 1,160 docs / 99,571 passages |
| `bhsd` | dictionary | nc | wired · manual | 17,839 entries |
| `cbeta` | texts | nc | wired · manual | 4,323 docs / 10,867,827 passages |
| `derge-kangyur` | texts | open | wired · manual | 1,198 docs / 458,972 passages |
| `derge-tengyur` | texts | open | wired · manual | 3,362 docs / 890,184 passages |
| `dpd` | dictionary | nc | wired · manual | 89,860 entries |
| `dsbc` | texts | nc | wired · manual | 427 docs / 162,308 passages |
| `e84000` | texts | nc | wired · manual | 388 docs / 124,223 passages / 56,794 entries |
| `gretil` | texts | nc | wired · manual | 784 docs / 714,263 passages |
| `late-han-transcriptions` | dictionary | attribution | wired · manual | 644 entries |
| `lotsawa-house` | texts | nc | wired · manual | 6,388 docs / 413,067 passages |
| `mitra-parallel` | texts | nc | wired · frozen | 16,172 docs / 3,381,310 passages |
| `mvp` | dictionary | open | wired · manual | 9,379 entries |
| `osbct` | texts | nc | wired · frozen | 118 docs / 89,512 passages |
| `pali-canon-lemmas` | feature module | nc | not yet wired | lemma layer — DPD lemmas and gold judgments on the SuttaCentral Pāli canon |
| `polyglotta-tlb` | texts | attribution | wired · manual | 238 docs / 134,739 passages |
| `ptg` | dictionary | attribution | wired · manual | 4,276 entries |
| `pts-ped` | dictionary | nc | wired · frozen | 15,654 entries |
| `rkts-kanjur` | texts | attribution | wired · manual | 1,914 docs / 1,182,652 passages |
| `sarit` | texts | attribution | wired · manual | 83 docs / 346,313 passages |
| `suttacentral` | texts | open | wired · auto | 12,409 docs / 700,022 passages |
| `tipitaka-lk` | texts | research_private | wired · auto | 563 docs / 456,965 passages |

Private research materials are not listed.

**Languages on this desk** <span title="read live from the catalog">(live doc-or-entry counts as of 25 December 2026)</span>: `pli` 113,205 · `xct` 72,766 · `san` 32,115 · `lzh` 12,045 · `eng` 7,164 · `san-Latn` 1,308 · `cmg` 1,069 · `mnc` 1,068 · `zho` 409 · `en` 389 … and 12 more (`nabu axis buddhist` lists all).

**Carried in by multilingual packs** (`lotsawa-house` — whole-source members whose other languages ride along, as of 25 December 2026): `fra` 624 · `spa` 333 · `deu` 277 · `por` 142 · `ita` 74 … and 1 more (`nabu axis buddhist` lists all).

## The desk's instruments

- **Cross-canon by design:** SuttaCentral (the Pali canon and the Āgamas),
  SARIT, GRETIL whole (only part is Buddhist — the honest whole-source
  note), and CBETA (the Buddhist canon in Literary Chinese).
- Monier-Williams is reachable through the Indic overlap; no alignment work
  rides this desk.

## Working the buddhist desk

The generic desk surfaces — every desk answers to these, in working
order (enable once, sync, then query):

```
nabu enable buddhist               # first time: put this desk's shelves in this box's profile
nabu sync buddhist                 # fetch/refresh the desk's enabled members
nabu list --axis buddhist          # the shelf census, this desk only
nabu axis buddhist                 # the desk card: members, holdings, gold coverage
nabu search WORD --axis buddhist   # a query scoped to this desk's shelves
```

This desk's own surfaces:

```
nabu search dharma --axis buddhist    # one query across the Pali, Sanskrit and Chinese canons
nabu search dukkha --lang pli --axis buddhist  # the Pali canon
nabu search 涅槃 --lang lzh --axis buddhist  # CBETA's Literary Chinese — nirvāṇa in the Taishō
nabu parallels urn:nabu:suttacentral:an1.11-20:an1.11:1.1  # reception and echo across the canon — the AN refrain found in SN
nabu formulas urn:nabu:suttacentral:an1 --lang pli  # the repeated formulas of the Aṅguttara, mined from the Pali lane
```


## Ask your model

With the [MCP server]({{ '/tools/#ask-your-model' | relative_url }}) connected, this desk answers conversational research questions. Each example ran live against this library:

- **“What are the Chinese parallels to the Saccavibhaṅga Sutta?”** → `nabu_links urn:nabu:suttacentral:mn141` — SuttaCentral's curated parallels as edges: MN 141 ↔ 中阿含經 31 (分別聖諦經, the Madhyama Āgama parallel, lzh) plus DN 22 and two Ekottara Āgama parallels — cross-canon navigation in one call.

## Terminal setup

- **Sanskrit / Pali (IAST):** **Noto Sans Mono**; Devanagari needs a
  conjunct-capable fallback (system default is fine).
- **CBETA Literary Chinese (lzh):** install the Noto CJK casks plus
  **Jigmo** for rare Ext-B+ Han, and keep iTerm2's "treat ambiguous-width
  as double-width" **off** to match nabu's narrow measurement.

The full guidance, per script, is on the [display page](https://github.com/arvicco/nabu/blob/main/docs/display.md).

---

One of the [32 research desks]({{ '/axis/' | relative_url }}); the flat shelf map is [The Library]({{ '/library/' | relative_url }}) and the reasoning is [docs/axes.md](https://github.com/arvicco/nabu/blob/main/docs/axes.md).
