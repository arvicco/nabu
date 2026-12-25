---
title: "Cuneiform — The Assyriologist"
permalink: /axis/cuneiform/
description: >-
  The Assyriologist's desk: its shelves, instruments, CLI recipes and terminal setup.
---

> The Assyriologist — Sumerian, Akkadian, Ugaritic, Hittite: the tablet world entire.

The cuneiform-culture shelves: Oracc and CDLI, ETCSL's Sumerian literature, eBL's fragments, the Copenhagen Ugaritic Corpus (alphabetic cuneiform), and TLHdig shared with the Hittitologist.

New here? The [Quickstart]({{ '/quickstart/' | relative_url }}) sets up the library in minutes.

## The shelves

A source wears every desk it serves — these eighteen answer this desk. Holdings are read live from the catalog and dated; a shelf with nothing synced yet says so.

| Source | Holds | License | Status | Holdings <span title="read live from the catalog">(as of 25 December 2026)</span> |
|---|---|---|---|---|
| `achemenet` | texts | attribution | wired · manual | 2,774 docs / 2,774 passages |
| `cdli` | tablet catalog | attribution | wired · manual | 353,156 docs / 2,186,961 passages |
| `cigs` | feature module | attribution | wired · manual | cuneiform site index — the findspot links of the tablets |
| `cuc` | tablets | nc | wired · manual | 455 docs / 9,390 passages |
| `ebl` | tablets | nc | wired · manual | 23,288 docs / 325,728 passages |
| `edubba-overlay` | feature module | attribution | wired · manual | didactic overlay — course keywords and chapters on the sign cards |
| `etcsl` | texts | nc | wired · frozen | 775 docs / 42,577 passages |
| `mtaac` | texts | open | wired · manual | 977 docs / 10,461 passages |
| `oracc` | tablets | open | wired · manual | 141,993 docs / 2,235,206 passages / 280,190 entries |
| `osl` | feature module | open | wired · manual | Oracc Sign List — signs, values and codepoints behind nabu signs |
| `pna` | feature module | attribution | wired · manual | person authority of the Neo-Assyrian Empire, with attestations |
| `rsti` | texts | nc | wired · manual | 5,147 docs / 3,305 passages |
| `seal` | texts | research_private | wired · manual | 408 docs / 14,953 passages |
| `tlhdig` | tablets | attribution | wired · manual | 25,287 docs / 433,762 passages |
| `ud` | treebank | nc | wired · manual | 143 docs / 430,465 passages |
| `wiktionary-akk` | dictionary | attribution | wired · manual | 1,348 entries |
| `wiktionary-hit` | dictionary | attribution | wired · manual | 481 entries |
| `wiktionary-sux` | dictionary | attribution | wired · manual | 2,499 entries |

**Languages on this desk** <span title="read live from the catalog">(live doc-or-entry counts as of 25 December 2026)</span>: `sux` 296,770 · `akk` 204,381 · `qpn` 102,789 · `und` 75,105 · `hit` 38,062 · `akk-x-stdbab` 27,276 · `eng` 20,659 · `akk-x-neoass` 19,031 · `qpc` 9,035 · `akk-x-neobab` 7,785 … and 35 more (`nabu axis cuneiform` lists all).

**Carried in by multilingual packs** (`ud` — whole-source members whose other languages ride along, as of 25 December 2026): `orv` 9 · `fi` 8 · `et` 6 · `pro` 6 · `oge` 5 … and 38 more (`nabu axis cuneiform` lists all).

## The desk's instruments

- **The tablet world:** ORACC (royal inscriptions, lexical lists, gold
  Akkadian/Sumerian lemmatization, aligned English), the CDLI catalog,
  ETCSL's Sumerian literature, eBL's Fragmentarium, the Copenhagen Ugaritic
  Corpus (alphabetic cuneiform), and TLHdig shared with the Hittitologist.
- **The fragment desk:** ORACC is in the `--fuzzy` trigram index, so
  `search --fuzzy … --axis cuneiform` finds broken lines.
- **The deepest timeline:** ORACC's catalogue and regnal dates put 21,558
  documents on the calendar — `--century -7` reaches the Assyrian letters.

## Working the cuneiform desk

The generic desk surfaces — every desk answers to these, in working
order (enable once, sync, then query):

```
nabu enable cuneiform               # first time: put this desk's shelves in this box's profile
nabu sync cuneiform                 # fetch/refresh the desk's enabled members
nabu list --axis cuneiform          # the shelf census, this desk only
nabu axis cuneiform                 # the desk card: members, holdings, gold coverage
nabu search WORD --axis cuneiform   # a query scoped to this desk's shelves
```

This desk's own surfaces:

```
nabu show --random --source oracc     # pull a random tablet from the ORACC shelf
nabu show urn:nabu:oracc:saao-saa01:P224395:o.1-o.3 --parallel  # Akkadian beside its running English translation
nabu search --century -7 --axis cuneiform  # term-less browse — the 7th-century-BCE tablets on the regnal-date timeline, corpus order
nabu search --fuzzy "a-na LUGAL" --axis cuneiform  # trigram fragment search — "to the king", straight off the tablet
nabu search --lemma šarru --lang akk --axis cuneiform  # the gold ORACC Akkadian lemmatization — šarru behind every LUGAL
```


## Ask your model

With the [MCP server]({{ '/tools/#ask-your-model' | relative_url }}) connected, this desk answers conversational research questions. Each example ran live against this library:

- **“Attestations of šarru 'king' — as lemma, not spelling.”** → `nabu_search (lemma: šarru, lang: akk)` — Logographic LUGAL spellings resolved through ORACC's lemmatization — the first hits are the Cyrus Cylinder's opening lines, each with the surface form shown beside the lemma.

## Terminal setup

- ORACC, CDLI and ETCSL text is stored in **Latin transliteration**
  (subscript indices, `{d}`-style determinatives) — display.md ships no
  cuneiform font and none is required. No RTL or CJK concerns.

The full guidance, per script, is on the [display page](https://github.com/arvicco/nabu/blob/main/docs/display.md).

---

One of the [32 research desks]({{ '/axis/' | relative_url }}); the flat shelf map is [The Library]({{ '/library/' | relative_url }}) and the reasoning is [docs/axes.md](https://github.com/arvicco/nabu/blob/main/docs/axes.md).
