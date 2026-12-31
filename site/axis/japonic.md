---
title: "Japonic — The Japanologist"
permalink: /axis/japonic/
description: >-
  The Japanologist's desk: its shelves, instruments, CLI recipes and terminal setup.
---

> The Japanologist — Old Japanese song to the Sino-Japanese dictionary tradition.

The Japanese lane, premodern-first: Genji in Ikeda's critical edition at manuscript-line grain, the Kokinshū and two Man'yōshū witnesses in NIJL's TEI, the みんなで翻刻 crowd-transcription mass, and the NRCT historical gazetteer — beside the ONCOJ corpus and lexicon, EDRDG's dictionaries, HDIC and Unihan shared with the Sinologist, and the kaikki ojp extract riding wiktionary-recon.

The desk spans two eras of Japanese. Old Japanese (ojp) is live
through ONCOJ and its lexicon; the modern lane is **Aozora Bunko**
(青空文庫) — the public-domain library at paragraph grain, 17,121
works live below. Its scope is PD text ONLY: discovery excludes the
in-copyright works before any file is touched. Ruby (振り仮名) readings ride as annotations over the base text,
never spliced into it; the 底本 colophon is carried as document metadata.

**Main holdings** <span title="read live from the catalog">(largest first, as of 30 December 2026)</span>: NDL 次世代デジタルライブラリー (`ndl-kotenseki`) · Aozora Bunko 青空文庫 (`aozora`) · EDRDG (`edrdg`) · みんなで翻刻 honkoku-data (`honkoku`) · Unihan (`unihan`). The full table of sources is [below](#the-shelves).

New here? The [Quickstart]({{ '/quickstart/' | relative_url }}) sets up the library in minutes.

## The desk's instruments

- **The Japanese lane:** the ONCOJ Old Japanese corpus and its lexicon,
  EDRDG's dictionaries (JMdict / KANJIDIC family — these feed `nabu char`'s
  kun/on readings and the Jōyō/JLPT/frequency lines), HDIC and Unihan
  shared with the Sinologist, KRADFILE's radical-component index, and the
  kaikki ojp extract on `wiktionary-recon`.
- **The kyūjitai↔shinjitai reform fold:** modern (`jpn`)
  search folds old-form, new-form and merged spellings onto one skeleton —
  matching modern reading habits, onto the SAME skeleton the Sinologist's
  Han fold uses, so Aozora and kanripo meet. Two lanes: the held Unihan
  kJinmeiyoKanji name-kanji pairs, PLUS a KANJIDIC2-jōyō lane (744 fold
  entries) that lands the high-frequency non-name pairs 學/学, 體/体, 醫/医,
  觀/観 and admits the famous merges (辨/瓣/辯 → 弁). `nabu search --exact`
  is the glyph-literal escape hatch when you need 弁 apart from 辨/瓣/辯.
  `nabu char` cross-references each authoritative jinmeiyō pair's
  kyūjitai/shinjitai (conventions §9).

## Working the japonic desk

The generic desk surfaces — every desk answers to these, in working
order (enable once, sync, then query):

```
nabu enable japonic               # first time: put this desk's shelves in this box's profile
nabu sync japonic                 # fetch/refresh the desk's enabled members
nabu list --axis japonic          # the shelf census, this desk only
nabu axis japonic                 # the desk card: members, holdings, gold coverage
nabu search WORD --axis japonic   # a query scoped to this desk's shelves
```

This desk's own surfaces:

```
nabu char 天                           # the character card, with KANJIDIC2 readings and desk codes
nabu char 國                           # the reform cross-reference — a kyūjitai names its shinjitai 国
nabu search 学                         # folds to 學 (and 弁 finds 辨/瓣/辯) — modern reading habits across jpn/lzh
nabu search 弁 --exact                 # the glyph-literal escape hatch — only the stored 弁, not the merged olds
nabu search --char-component 木 --strokes 8-12  # KRADFILE component containment on the Han corpus
nabu search --radical 75 --axis japonic  # the KangXi-radical filter
nabu show urn:nabu:oncoj:MYS.1.1      # Man'yōshū 1.1 — romanization layer per ONCOJ's design
nabu search 吾輩は猫である --lang jpn        # Sōseki's opening line, top hit on the Aozora reading shelf
```


## Ask your model

With the [MCP server]({{ '/tools/#ask-your-model' | relative_url }}) connected, this desk answers conversational research questions. Each example ran live against this library:

- **“Old Japanese lines about mountains?”** → `nabu_search yama (lang: ojp)` — Kojiki kayō and Man'yōshū lines (unebwi yama — Mount Unebi) — the ONCOJ shelf stores romanized Old Japanese, so type romaji.

## The shelves

A source wears every desk it serves — these 27 answer this desk. Holdings are read live from the catalog and dated; a shelf with nothing synced yet says so.

| Source | Name | Holds | License | Holdings <span title="read live from the catalog">(as of 30 December 2026)</span> |
|---|---|---|---|---|
| `ainu-ud` | Universal Dependencies for Ainu | texts | attribution | 13 docs / 4,324 passages |
| `aozora` | Aozora Bunko 青空文庫 | texts | open | 17,195 docs / 2,991,807 passages |
| `edrdg` | EDRDG — KANJIDIC2 + JMdict (Electronic Dictionary Research and Development Group) | dictionary | attribution | 231,322 entries |
| `engishiki` | Engishiki (延喜式) — the critical text of the National Museum of Japanese History, with translations | texts | attribution | 30 docs / 2,326 passages |
| `hachidaishu` | Hachidaishū | annotated corpus | attribution | 8 docs / 9,499 passages |
| `haga-jinmei` | Haga Jinmei Dictionary Dataset | dictionary | open | 54,558 entries |
| `hdic` | HDIC — Hanzi Dictionaries in Early Japan (Heian lexicography) | dictionary | attribution | 96,414 entries |
| `honkoku` | みんなで翻刻 honkoku-data | texts | attribution | 6,326 docs / 135,208 passages |
| `ja-wikisource` | Japanese Wikisource | texts | attribution | 838 docs / 88,745 passages |
| `kokubunken` | NIJL kokubunken TEI | texts | attribution | 3 docs / 1,723 passages |
| `kouigenji` | 校異源氏物語テキストDB | texts | attribution | 54 docs / 25,065 passages |
| `kradfile` | KRADFILE — EDRDG kanji→component decomposition index (Raine, Breen & EDRDG) | dictionary | attribution | 6,355 entries |
| `ndl-kotenseki` | NDL 次世代デジタルライブラリー | texts · [print tier]({{ '/library/' | relative_url }}#the-two-tiers) | open | 73,090 docs / 4,069,077 passages |
| `ninjal-textdb` | NINJAL Text Data Sets for Research on the History of Japanese | texts | attribution | 3 docs / 22,105 passages / 32,878 entries |
| `nrct` | NRCT — 日本歴史地名大系 historical placenames (gazetteer instrument) | feature module | attribution | historical placenames of Japan — the Japanese place lane |
| `okinawa-go-jiten` | Okinawa-go Jiten 沖縄語辞典 | dictionary | attribution | 14,549 entries |
| `omoro-soshi` | Multilingual Wikisource | texts | attribution | 22 docs / 1,626 passages |
| `oncoj` | ONCOJ — Oxford-NINJAL Corpus of Old Japanese (release 2021-12-26) | annotated corpus | attribution | 4,991 docs / 33,192 passages |
| `oncoj-lexicon` | ONCOJ lexicon — Old Japanese dictionary database (release 2021-12-26) | dictionary | attribution | 5,869 entries |
| `robbeetstriangulation` | Robbeets et al. 2021 Transeurasian basic-vocabulary cognate sets | dictionary | attribution | 3,173 entries |
| `ud` | Universal Dependencies treebanks | treebank | nc | 143 docs / 430,465 passages |
| `unihan` | Unihan — the Unicode Han Database | dictionary | open | 102,998 entries |
| `wiktionary-ain` | Wiktionary Ainu | dictionary | attribution | 2,078 entries |
| `wiktionary-jpx-pro` | Wiktionary Proto-Japonic | dictionary | attribution | 470 entries |
| `wiktionary-jpx-ryu-pro` | Wiktionary Proto-Ryukyuan | dictionary | attribution | 483 entries |
| `wiktionary-recon` | Wiktionary reconstructions + attested Celtic, Italic, Etruscan, Old Japanese and Chinese | dictionary | attribution | 376,415 entries |
| `wiktionary-ryu` | Wiktionary Okinawan | dictionary | attribution | 1,203 entries |

**Languages on this desk** <span title="read live from the catalog">(live doc-or-entry counts as of 30 December 2026)</span>: `jpn` 455,225 · `zho` 430,294 · `lzh` 63,831 · `ryu` 15,774 · `ojp` 11,413 · `tut` 3,173 · `ain` 2,091 · `jpx-ryu-pro` 483 · `jpx-pro` 470 · `eng` 2.

**Carried in by multilingual packs** (`ud`, `wiktionary-recon` — whole-source members whose other languages ride along, as of 30 December 2026): `xcl` 8,544 · `sga` 6,691 · `gem-pro` 5,749 · `gmw-pro` 5,578 · `sla-pro` 5,461 … and 57 more (`nabu axis japonic` lists all).

## Terminal setup

- **Kana / kanji (ojp):** ONCOJ carries romanization and original layers by
  its own design (man'yōgana rides the annotations, not the romanized KWIC).
  Install the Noto CJK casks plus **Jigmo**, and keep iTerm2's
  ambiguous-width toggle **off**. nabu models CJK cell width, so aligned
  columns stay aligned.
- **Gaiji (Aozora):** Aozora's not-yet-encoded characters
  resolve at parse — JIS X 0213 kuten and explicit `U+XXXX` notations map
  mechanically through `config/jis0213`; component-description-only
  notations stay verbatim loud sentinels. On the render side `--display
  reading` runs the four-rung gaiji ladder (faithful glyph → IDS
  composition → marked `⌈substitute⌉` → ⬚ box), and `--display diplomatic`
  keeps the refs byte-honest; the IDS rung, empty for kanripo, is live
  machinery here since Aozora's gaiji are largely IDS compositions
  (docs/display.md §1a).

The full guidance, per script, is on the [display page](https://github.com/arvicco/nabu/blob/main/docs/display.md).

---

One of the [32 research desks]({{ '/axis/' | relative_url }}); the flat shelf map is [The Library]({{ '/library/' | relative_url }}) and the reasoning is [docs/axes.md](https://github.com/arvicco/nabu/blob/main/docs/axes.md).
