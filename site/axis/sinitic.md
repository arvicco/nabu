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

**Main holdings** <span title="read live from the catalog">(largest first, as of 30 December 2026)</span>: CBETA (`cbeta`) · Kanripo (`kanripo`) · MITRA-parallel (`mitra-parallel`) · Classical-Modern (`classical-modern`) · SuttaCentral (`suttacentral`). The full table of sources is [below](#the-shelves).

New here? The [Quickstart]({{ '/quickstart/' | relative_url }}) sets up the library in minutes.

## Examples

{% include desk_examples/sinitic.md %}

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

## The shelves

A source wears every desk it serves — these 39 answer this desk. Holdings are read live from the catalog and dated; a shelf with nothing synced yet says so.

| Source | Name | Holds | License | Holdings <span title="read live from the catalog">(as of 30 December 2026)</span> |
|---|---|---|---|---|
| `babelstone-ids` | BabelStone IDS — Ideographic Description Sequences for CJK Ideographs (Andrew West) | dictionary | open | 97,680 entries |
| `baley-manuscripts` | Baley excavated-manuscript alignments | texts | attribution | 19 docs / 4,626 passages |
| `baxter-sagart` | Baxter-Sagart Old Chinese reconstruction | dictionary | attribution | 9,918 entries |
| `cbdb` | CBDB — China Biographical Database (prosopography instrument) | feature module | nc | China Biographical Database — the person index behind nabu person |
| `cbeta` | CBETA — Chinese Buddhist Electronic Text Archive (Taishō, Xuzangjing, Koreana, Jiaxing, Nanchuan + the historical canon editions; TEI P5) | texts | nc | 4,323 docs / 10,867,827 passages |
| `chgis` | CHGIS/TGAZ | feature module | open | temporal gazetteer of historical China — the Sinitic place lane |
| `classical-modern` | Classical-Modern — Classical↔Modern Chinese parallel corpus (NiuTrans) | texts | attribution | 14,608 docs / 1,944,934 passages |
| `dongguk-jeongun` | Dongguk jeongun 東國正韻 | dictionary | attribution | 16,386 entries |
| `hdic` | HDIC — Hanzi Dictionaries in Early Japan (Heian lexicography) | dictionary | attribution | 96,414 entries |
| `kabc-bj` | Korean Buddhist collected works 韓國佛敎全書 | texts | research_private | 1 docs / 37 passages |
| `kanripo` | Kanripo — Kanseki Repository 漢籍リポジトリ (waves 1–3: KR1 classics, KR2 histories, KR3 masters, KR4 belles-lettres, KR5 Daoist canon) | texts | attribution | 5,126 docs / 4,572,314 passages |
| `kr-gaiji` | KR-Gaiji — Kanseki Repository not-yet-encoded characters (gaiji resolution map) | feature module | attribution | rare-glyph map for the Kanripo texts |
| `late-han-transcriptions` | Baley, Chinese Transcription of Buddhist Terms in the Late Hàn Dynasty | dictionary | attribution | 644 entries |
| `lzh-collection` | nk2028 Classical Chinese Collection | texts | open | 20 docs / 42,303 passages |
| `menggu-ziyun` | menggu-ziyun-data | dictionary | attribution | 9,446 entries |
| `mitra-parallel` | MITRA-parallel — Sanskrit–Tibetan–Chinese aligned Buddhist corpus (Dharmamitra, v3) | texts | nc | 16,172 docs / 3,381,310 passages |
| `obimd` | OBIMD — Oracle Bone Inscriptions Multi-modal Dataset (KLOBIP) | texts | attribution | 10,077 docs / 21,941 passages |
| `peirosst` | Peiros 2004 Comparative Sino-Tibetan Wordlists | dictionary | nc | 1,806 entries |
| `polyglotta-tlb` | Thesaurus Literaturae Buddhicae | texts | attribution | 238 docs / 134,739 passages |
| `qieyun-restored` | qieyun-restored — 切韻 Fujita restoration (nk2028) | dictionary | attribution | 11,158 entries |
| `sagartst` | Sagart et al. 2019 Sino-Tibetan Database of Lexical Cognates | dictionary | attribution | 5,120 entries |
| `shuowen` | 說文解字 Shuowen Jiezi | dictionary | attribution | 11,081 entries |
| `suttacentral` | SuttaCentral — bilara-data segmented canon (Pali Tipiṭaka + Chinese Āgamas + aligned English) | texts | open | 12,410 docs / 700,072 passages |
| `tianyige` | Tianyige Ming examination records | texts | open | 312 docs / 38,711 passages |
| `tls` | TLS — Thesaurus Linguae Sericae (tls-kr/tls-data: concepts + words) | dictionary | attribution | 23,179 entries |
| `tshet-uinh` | tshet-uinh-data | dictionary | open | 42,563 entries |
| `ud` | Universal Dependencies treebanks | treebank | nc | 143 docs / 430,465 passages |
| `unihan` | Unihan — the Unicode Han Database | dictionary | open | 102,998 entries |
| `viet-wikisource` | Đại Việt classical shelf | texts | attribution | 32 docs / 7,674 passages |
| `wenhai` | The Digital Wenhai v1.1 | dictionary | attribution | 3,085 entries |
| `wiktionary-recon` | Wiktionary reconstructions + attested Celtic, Italic, Etruscan, Old Japanese and Chinese | dictionary | attribution | 376,415 entries |
| `wiktionary-sit-pro` | Wiktionary Proto-Sino-Tibetan | dictionary | attribution | 389 entries |
| `wiktionary-txg` | Wiktionary Tangut | dictionary | attribution | 1,890 entries |
| `wiktionary-tyz` | Wiktionary Tày | dictionary | attribution | 1,501 entries |
| `wiktionary-vi` | Wiktionary Vietnamese | dictionary | attribution | 52,107 entries |
| `wiktionary-za` | Wiktionary Zhuang | dictionary | attribution | 3,577 entries |
| `zh-wikisource` | Chinese Wikisource | texts | attribution | 1,238 docs / 71,547 passages |
| `zhangrgyalrong` | Zhang, Jacques & Lai 2019 A study of cognates between Gyalrong and Old Chinese | dictionary | nc | 122 entries |
| `zhongyuan` | zhongyuan-data | dictionary | open | 5,877 entries |

**Languages on this desk** <span title="read live from the catalog">(live doc-or-entry counts as of 30 December 2026)</span>: `zho` 543,722 · `lzh` 99,885 · `ltc` 58,680 · `vi` 52,107 · `och` 38,234 · `jpn` 32,608 · `okm` 16,386 · `cmn` 7,387 · `pli` 7,289 · `sit` 7,048 … and 13 more (`nabu axis sinitic` lists all).

**Carried in by multilingual packs** (`ud`, `wiktionary-recon` — whole-source members whose other languages ride along, as of 30 December 2026): `xcl` 8,544 · `sga` 6,691 · `gem-pro` 5,749 · `gmw-pro` 5,578 · `sla-pro` 5,461 … and 53 more (`nabu axis sinitic` lists all).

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
