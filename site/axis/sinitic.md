---
title: "Sinitic — The Sinologist"
permalink: /axis/sinitic/
description: >-
  The Sinologist's desk: its shelves, instruments, CLI recipes and terminal setup.
---

> The Sinologist — the classical Chinese written world and its phonological deep past.

Literary and classical Chinese with its reconstruction instruments: Kanripo and CBETA, TLS, Baxter-Sagart and the Qieyun-system database, Unihan, the Heian hanzi dictionaries, the UD lzh treebanks, SuttaCentral's Agamas, the kaikki zh extract riding wiktionary-recon — the Đại Việt classical shelf (the sinographic cosmopolis reaching Vietnam, as sillok reaches Korea) — and the desk's instruments: the CHGIS historical gazetteer (TGAZ placenames, 221 BCE–1911) and the CBDB prosopography artifact (~658k persons, held for the persons-layer ruling).

One search skeleton spans the scripts: traditional, simplified and
z-variant spellings fold together, so a modern-script query reaches the
traditional-script corpus — and the character instruments meet on the
`nabu char` card, a Han character answered across its structure, sound
and attestation.

New here? The [Quickstart]({{ '/quickstart/' | relative_url }}) sets up the library in minutes.

## The shelves

A source wears every desk it serves — these 36 answer this desk. Holdings are read live from the catalog and dated; a shelf with nothing synced yet says so.

| Source | Holds | License | Status | Holdings <span title="read live from the catalog">(as of 25 December 2026)</span> |
|---|---|---|---|---|
| `babelstone-ids` | dictionary | open | wired · manual | 97,680 entries |
| `baley-manuscripts` | texts | attribution | wired · manual | 19 docs / 4,626 passages |
| `baxter-sagart` | dictionary | attribution | wired · manual | 9,918 entries |
| `cbdb` | feature module | nc | wired · manual | China Biographical Database — the person index behind nabu person |
| `cbeta` | texts | nc | wired · manual | 4,323 docs / 10,867,827 passages |
| `chgis` | feature module | open | wired · manual | temporal gazetteer of historical China — the Sinitic place lane |
| `classical-modern` | texts | attribution | wired · manual | 14,608 docs / 1,944,934 passages |
| `hdic` | dictionary | attribution | wired · manual | 96,414 entries |
| `kanripo` | texts | attribution | wired · manual | 5,126 docs / 4,572,314 passages |
| `kr-gaiji` | feature module | attribution | wired · manual | rare-glyph map for the Kanripo texts |
| `late-han-transcriptions` | dictionary | attribution | wired · manual | 644 entries |
| `lzh-collection` | texts | open | wired · manual | 20 docs / 42,303 passages |
| `menggu-ziyun` | dictionary | attribution | wired · manual | 9,446 entries |
| `mitra-parallel` | texts | nc | wired · frozen | 16,172 docs / 3,381,310 passages |
| `obimd` | texts | attribution | wired · manual | 10,077 docs / 21,941 passages |
| `peirosst` | dictionary | nc | wired · manual | 1,806 entries |
| `polyglotta-tlb` | texts | attribution | wired · manual | 238 docs / 134,739 passages |
| `qieyun-restored` | dictionary | attribution | wired · manual | 11,158 entries |
| `sagartst` | dictionary | attribution | wired · manual | 5,120 entries |
| `shuowen` | dictionary | attribution | wired · manual | 11,081 entries |
| `suttacentral` | texts | open | wired · auto | 12,409 docs / 700,022 passages |
| `tianyige` | texts | open | wired · frozen | 312 docs / 38,711 passages |
| `tls` | dictionary | attribution | wired · manual | 23,179 entries |
| `tshet-uinh` | dictionary | open | wired · manual | 42,563 entries |
| `ud` | treebank | nc | wired · manual | 143 docs / 430,465 passages |
| `unihan` | dictionary | open | wired · manual | 102,998 entries |
| `viet-wikisource` | texts | attribution | wired · manual | 32 docs / 7,674 passages |
| `wenhai` | dictionary | attribution | wired · manual | 3,085 entries |
| `wiktionary-recon` | dictionary | attribution | wired · manual | 376,415 entries |
| `wiktionary-sit-pro` | dictionary | attribution | wired · manual | 389 entries |
| `wiktionary-tyz` | dictionary | attribution | wired · manual | 1,501 entries |
| `wiktionary-vi` | dictionary | attribution | wired · manual | 52,107 entries |
| `wiktionary-za` | dictionary | attribution | wired · manual | 3,577 entries |
| `zh-wikisource` | texts | attribution | wired · manual | 1,238 docs / 71,547 passages |
| `zhangrgyalrong` | dictionary | nc | wired · manual | 122 entries |
| `zhongyuan` | dictionary | open | wired · manual | 5,877 entries |

**Languages on this desk** <span title="read live from the catalog">(live doc-or-entry counts as of 25 December 2026)</span>: `zho` 543,722 · `lzh` 99,884 · `ltc` 58,680 · `vi` 52,107 · `och` 38,234 · `jpn` 32,608 · `cmn` 7,387 · `pli` 7,289 · `sit` 7,048 · `xct` 5,985 … and 12 more (`nabu axis sinitic` lists all).

**Carried in by multilingual packs** (`ud`, `wiktionary-recon` — whole-source members whose other languages ride along, as of 25 December 2026): `xcl` 8,544 · `sga` 6,691 · `gem-pro` 5,749 · `gmw-pro` 5,578 · `sla-pro` 5,461 … and 53 more (`nabu axis sinitic` lists all).

## The desk's instruments

- **Literary and classical Chinese with its phonology:** Kanripo (the
  largest single shelf) and CBETA, the UD lzh treebanks, SuttaCentral's
  Āgamas, and the kaikki zh extract on `wiktionary-recon`.
- **The reconstruction instruments:** Baxter-Sagart Old Chinese
  (`baxter-sagart`), the Qieyun-system Middle Chinese database
  (`tshet-uinh`), Unihan, the Heian hanzi dictionaries (`hdic`, held),
  BabelStone IDS decomposition, and TLS at the sense grain.
- **The character desk:** `nabu char` joins every shelf onto one glyph, and
  `search --radical/--strokes/--char-component` filters the Han corpus.

## Working the sinitic desk

The generic desk surfaces — every desk answers to these, in working
order (enable once, sync, then query):

```
nabu enable sinitic               # first time: put this desk's shelves in this box's profile
nabu sync sinitic                 # fetch/refresh the desk's enabled members
nabu list --axis sinitic          # the shelf census, this desk only
nabu axis sinitic                 # the desk card: members, holdings, gold coverage
nabu search WORD --axis sinitic   # a query scoped to this desk's shelves
```

This desk's own surfaces:

```
nabu char 棄                           # the character card — strokes, radical, IDS, OC/MC, TLS senses
nabu search --char-component 木 --strokes 8-12  # component containment AND a total-stroke range
nabu search --radical 75 --axis sinitic  # the KangXi-radical filter on Han passages
nabu define 道 --long                  # TLS at the sense grain, with classical attestation
nabu show urn:nabu:kanripo:KR1h0004:001:1a --display reading  # gaiji &KR…; refs resolved to the real glyph or a placeholder
```


## Ask your model

With the [MCP server]({{ '/tools/#ask-your-model' | relative_url }}) connected, this desk answers conversational research questions. Each example ran live against this library:

- **“Scan 仁義 usage across the Chinese canon.”** → `nabu_concord 仁義 (lang: lzh)` — KWIC rows in corpus order from CBETA's historiographical treatises — left context, keyword, right context in the pristine text.

## Terminal setup

- **Han (lzh, kanripo):** nabu measures CJK cells (`Nabu::Display.width`),
  so KWIC columns line up; `--display reading` resolves `&KR\d+;` gaiji.
- Install `font-noto-sans-cjk-sc`, `-tc` and `-jp` for the common
  ideographs, and **Jigmo** (covers every encoded Han) for the Extension-B+
  tail the kanripo shelf reaches. Keep iTerm2's "treat ambiguous-width as
  double-width" **off** to match nabu's narrow measurement.

The full guidance, per script, is on the [display page](https://github.com/arvicco/nabu/blob/main/docs/display.md).

---

One of the [32 research desks]({{ '/axis/' | relative_url }}); the flat shelf map is [The Library]({{ '/library/' | relative_url }}) and the reasoning is [docs/axes.md](https://github.com/arvicco/nabu/blob/main/docs/axes.md).
