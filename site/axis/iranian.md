---
title: "Iranian — The Iranologist"
permalink: /axis/iranian/
description: >-
  The Iranologist's desk: its shelves, instruments, CLI recipes and terminal setup.
---

> The Iranologist — the Avesta to the Achaemenid inscriptions, Old Iranian liturgy toward Middle Persian.

The Iranian-language lane, Zoroastrian canon at its heart: the TITUS Avesta (Old Iranian liturgy — grant-gated private research, not a public holding) and the Old Persian of the Achaemenid royal inscriptions, which ride the ORACC and CDLI cuneiform shelves whole — their trilinguals' Old Persian column the desk's shared lane with the tablet world — classical Persian literature (Hafez's Divan with its aligned English, perseus-farsilit) — and the Middle Iranian east: Skjærvø's British Library Khotanese editions, the Invisible East catalog's Khotanese/Sogdian/Bactrian/Judeo-Persian documents, and the trilingual ŠKZ inscription with its Parthian and Middle Persian columns.

The desk's heart, the **Avesta** (TITUS, `titus-avestan`), is PRIVATE
research material — held locally at its nc class and credited on every
serving surface, but
NOT a public library holding, so it is absent from the shelves table above and
the footnote there says so. What the desk publicly holds is the **Old Persian**
of the Achaemenid royal inscriptions, riding the shared cuneiform corpora
(ORACC's `ario`, the CDLI catalog) whole — only their Old Persian column is
Iranian.

**Main holdings** <span title="read live from the catalog">(largest first, as of 2 January 2027)</span>: ORACC (`oracc`) · CDLI (`cdli`) · Ganjoor (`ganjoor`) · CAB manuscript transliterations (`cab-manuscripts`) · Steingass, A Comprehensive Persian-English Dictionary (`steingass`). The full table of sources is [below](#the-shelves).

New here? The [Quickstart]({{ '/quickstart/' | relative_url }}) sets up the library in minutes.

## The desk's instruments

- **The Avestan text lane (ave):** the TITUS Avesta — full-text `search --lang
  ave` and citation `show` across the Yasna, Yašts and the rest. It is a text
  edition, not a treebank, so there is **no gold-lemma or morphology layer** —
  `--lemma`, `vocab` and `formulas` do not apply to this desk. Every serving
  surface carries the verbatim TITUS credit line (the grant's condition).
- **The Old Persian Achaemenid lane (peo):** the royal trilinguals — ORACC's
  `ario` (Achaemenid Royal Inscriptions online) and the CDLI catalog carry the
  Old Persian column of the Bīsotūn / Naqš-e Rostam inscriptions. Reach them
  with a peo-scoped `search` or through the cuneiform desk (both are
  whole-source members — only their Old Persian lane is Iranian).
- **Iranian comparanda through `etym`:** StarLing's PIE base carries Avestan
  (`ae`) and Other-Iranian reflex columns, reachable with `nabu etym` and the
  cognate lists — dual-tagging, so StarLing rides `etym` and its Iranian
  reflexes surface through the crosswalk rather than as a separate shelf here.

## Working the iranian desk

The generic desk surfaces — every desk answers to these, in working
order (enable once, sync, then query):

```
nabu enable iranian               # first time: put this desk's shelves in this box's profile
nabu sync iranian                 # fetch/refresh the desk's enabled members
nabu list --axis iranian          # the shelf census, this desk only
nabu axis iranian                 # the desk card: members, holdings, gold coverage
nabu search WORD --axis iranian   # a query scoped to this desk's shelves
```

This desk's own surfaces:

```
nabu show urn:nabu:titus-avestan:avest001:Y.0.1.a  # the frauuarāne creed (Y 0.1 a), the Avesta rendered with its verbatim TITUS credit line
nabu search mazda --lang ave          # Ahura Mazda across the Avestan lane (mazdaiiasnō, mazdā̊)
nabu show urn:nabu:titus-avestan:avest020:Y.19.1  # a citation prefix opens into every passage below it (Y.19.1.a, .b …)
```


## Ask your model

With the [MCP server]({{ '/tools/#ask-your-model' | relative_url }}) connected, this desk answers conversational research questions. Each example ran live against this library:

- **“Where does the Avesta invoke Ahura Mazdā?”** → `nabu_search "ahura mazda" (lang: ave)` — Yasna and Yašt passages (Y.19.1, Y.58.8, Yt.3.2 …) served under their nc class with the TITUS/editors credit line riding every card — research-private terms, honored in the payload.

## The shelves

A source wears every desk it serves — these twenty-four answer this desk. Holdings are read live from the catalog and dated; a shelf with nothing synced yet says so.

| Source | Name | Holds | License | Holdings <span title="read live from the catalog">(as of 2 January 2027)</span> |
|---|---|---|---|---|
| `bartholomae` | Bartholomae — Altiranisches Wörterbuch (1904), Corpus Avesticum Berolinense edition | dictionary | nc | 7,959 entries |
| `cab-corpus` | CAB Linguistic Corpus | texts | nc | 58 docs / 17,175 passages |
| `cab-manuscripts` | CAB manuscript transliterations | texts | nc | 76 docs / 231,012 passages |
| `cdli` | CDLI — Cuneiform Digital Library Initiative (2023-10 bulk-dump snapshot) | tablet catalog | attribution | 353,156 docs / 2,186,961 passages |
| `ganjoor` | Ganjoor — the Persian poetry library (classical poets) | texts | attribution | 126,165 docs / 1,453,355 passages |
| `iedc` | Invisible East Digital Corpus | texts | open | 1,316 docs / 5,493 passages |
| `openampd` | OpenAMPD — Open Archive of Middle Persian Documents (UC Berkeley) | texts | nc | 149 docs / 1,303 passages |
| `oracc` | ORACC — Open Richly Annotated Cuneiform Corpus | tablets | open | 142,324 docs / 2,240,930 passages / 282,554 entries |
| `parsipy-stems` | ParsiPy Middle Persian stem table | dictionary | open | 9,717 entries |
| `perseus-farsilit` | Perseus Digital Library | texts | attribution | 2 docs / 17,637 passages |
| `shkz` | ŠKZ | texts | open | 3 docs / 153 passages |
| `skjaervo-khotanese` | Skjaervø | texts | open | 2,357 docs / 14,574 passages |
| `steingass` | Steingass, A Comprehensive Persian-English Dictionary | dictionary | nc | 69,888 entries |
| `wiktionary-fa` | Wiktionary Persian | dictionary | attribution | 20,350 entries |
| `wiktionary-ira-pro` | Wiktionary Proto-Iranian | dictionary | attribution | 415 entries |
| `wiktionary-kho` | Wiktionary Khotanese | dictionary | attribution | 29 entries |
| `wiktionary-peo` | Wiktionary Old Persian | dictionary | attribution | 587 entries |
| `wiktionary-sog` | Wiktionary Sogdian | dictionary | attribution | 35 entries |
| `wiktionary-xbc` | Wiktionary Bactrian | dictionary | attribution | 168 entries |
| `wiktionary-xpr` | Wiktionary Parthian | dictionary | attribution | 59 entries |
| `wiktionary-xsc-pro` | Wiktionary Proto-Scythian | dictionary | attribution | 62 entries |
| `wiktionary-xsc-sak-pro` | Wiktionary Proto-Saka | dictionary | attribution | 8 entries |
| `wiktionary-xsc-sar-pro` | Wiktionary Proto-Sarmatian | dictionary | attribution | 19 entries |
| `wiktionary-xsc-skw-pro` | Wiktionary Proto-Saka-Wakhi | dictionary | attribution | 5 entries |

Private research materials are not listed.

**Languages on this desk** <span title="read live from the catalog">(live doc-or-entry counts as of 2 January 2027)</span>: `sux` 289,975 · `fas` 216,252 · `akk` 177,350 · `qpn` 103,070 · `und` 74,258 · `akk-x-stdbab` 27,786 · `eng` 20,422 · `akk-x-neoass` 19,031 · `hit` 14,678 · `pal` 10,031 … and 50 more (`nabu axis iranian` lists all).

## Terminal setup

- **Avestan (ave):** the TITUS Avesta is a scholarly Latin transliteration with
  combining diacritics (ā̊, ϑ, ṣ̌, t̰, ə) — no dedicated font is needed; any
  Unicode font with extended-Latin coverage renders them, and **Noto Sans
  Mono** in the terminal's non-ASCII slot gives uniform metrics. No RTL or CJK
  concerns.
- **Old Persian (peo):** the Achaemenid inscriptions ride ORACC and CDLI stored
  in Latin transliteration (the cuneiform desk's convention), so no cuneiform
  font is needed.

The full guidance, per script, is on the [display page](https://github.com/arvicco/nabu/blob/main/docs/display.md).

---

One of the [32 research desks]({{ '/axis/' | relative_url }}); the flat shelf map is [The Library]({{ '/library/' | relative_url }}) and the reasoning is [docs/axes.md](https://github.com/arvicco/nabu/blob/main/docs/axes.md).
