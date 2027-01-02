---
title: "Cuneiform — The Assyriologist"
permalink: /axis/cuneiform/
description: >-
  The Assyriologist's desk: its shelves, instruments, CLI recipes and terminal setup.
---

> The Assyriologist — Sumerian, Akkadian, Ugaritic, Hittite: the tablet world entire.

The cuneiform-culture shelves: Oracc and CDLI, ETCSL's Sumerian literature, eBL's fragments, the Copenhagen Ugaritic Corpus (alphabetic cuneiform), and TLHdig shared with the Hittitologist.

**Main holdings** <span title="read live from the catalog">(largest first, as of 2 January 2027)</span>: ORACC (`oracc`) · CDLI (`cdli`) · eBL Fragmentarium (`ebl`) · TLHdig (`tlhdig`) · ETCSL (`etcsl`). The full table of sources is [below](#the-shelves).

New here? The [Quickstart]({{ '/quickstart/' | relative_url }}) sets up the library in minutes.

## Examples

{% include desk_examples/cuneiform.md %}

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

## The shelves

A source wears every desk it serves — these twenty answer this desk. Holdings are read live from the catalog and dated; a shelf with nothing synced yet says so.

| Source | Name | Holds | License | Holdings <span title="read live from the catalog">(as of 2 January 2027)</span> |
|---|---|---|---|---|
| `achemenet` | Achemenet Babylonian | texts | attribution | 2,774 docs / 2,774 passages |
| `cdli` | CDLI — Cuneiform Digital Library Initiative (2023-10 bulk-dump snapshot) | tablet catalog | attribution | 353,156 docs / 2,186,961 passages |
| `cigs` | CIGS — Cuneiform Inscriptions Geographical Site Index (gazetteer instrument) | feature module | attribution | cuneiform site index — the findspot links of the tablets |
| `cuc` | CUC — Copenhagen Ugaritic Corpus (CACCHT/DT-UCPH, Text-Fabric tf/0.4.0) | tablets | nc | 455 docs / 9,390 passages |
| `ebl` | eBL Fragmentarium | tablets | nc | 39,465 docs / 645,687 passages |
| `edubba-overlay` | Edubba didactic overlay | feature module | attribution | didactic overlay — course keywords and chapters on the sign cards |
| `etcsl` | ETCSL — Electronic Text Corpus of Sumerian Literature (Oxford, revised edition 2006) | texts | nc | 775 docs / 42,577 passages |
| `hetkonk` | Konkordanz der hethitischen Keilschrifttafeln | feature module | attribution | catalogue of Hittite tablets — script dates and findspots |
| `mtaac` | MTAAC gold corpus | texts | open | 977 docs / 10,461 passages |
| `oracc` | ORACC — Open Richly Annotated Cuneiform Corpus | tablets | open | 142,324 docs / 2,240,930 passages / 282,554 entries |
| `osl` | OSL — the Oracc Sign List (cuneiform sign/value/codepoint instrument) | feature module | open | Oracc Sign List — signs, values and codepoints behind nabu signs |
| `pna` | PNA — A Social Network of the Prosopography of the Neo-Assyrian Empire (person authority) | feature module | attribution | person authority of the Neo-Assyrian Empire, with attestations |
| `rsti` | RSTI — Ras Shamra Tablet Inventory (U. Chicago CORPUS/OCHRE; the inscribed objects of Ugarit and Ras Ibn Hani) | texts | nc | 5,147 docs / 3,305 passages |
| `seal` | SEAL — Sources of Early Akkadian Literature | texts | research_private | 408 docs / 14,953 passages |
| `tlhdig` | TLHdig — Thesaurus Linguarum Hethaeorum digitalis (Beta 0.4, Zenodo 24373727) | tablets | attribution | 25,287 docs / 433,762 passages |
| `ud` | Universal Dependencies treebanks | treebank | nc | 143 docs / 430,465 passages |
| `wiktionary-akk` | Wiktionary Akkadian | dictionary | attribution | 1,348 entries |
| `wiktionary-elx` | Wiktionary Elamite | dictionary | attribution | 15 entries |
| `wiktionary-hit` | Wiktionary Hittite | dictionary | attribution | 481 entries |
| `wiktionary-sux` | Wiktionary Sumerian | dictionary | attribution | 2,499 entries |

**Languages on this desk** <span title="read live from the catalog">(live doc-or-entry counts as of 2 January 2027)</span>: `sux` 302,302 · `akk` 216,147 · `qpn` 103,070 · `und` 75,105 · `hit` 38,062 · `akk-x-stdbab` 27,786 · `eng` 20,802 · `akk-x-neoass` 19,031 · `qpc` 9,035 · `akk-x-neobab` 7,785 … and 35 more (`nabu axis cuneiform` lists all).

**Carried in by multilingual packs** (`ud` — whole-source members whose other languages ride along, as of 2 January 2027): `orv` 9 · `fi` 8 · `et` 6 · `pro` 6 · `oge` 5 … and 38 more (`nabu axis cuneiform` lists all).

## Terminal setup

- ORACC, CDLI and ETCSL text is stored in **Latin transliteration**
  (subscript indices, `{d}`-style determinatives) — display.md ships no
  cuneiform font and none is required. No RTL or CJK concerns.

The full guidance, per script, is on the [display page](https://github.com/arvicco/nabu/blob/main/docs/display.md).

---

One of the [32 research desks]({{ '/axis/' | relative_url }}); the flat shelf map is [The Library]({{ '/library/' | relative_url }}) and the reasoning is [docs/axes.md](https://github.com/arvicco/nabu/blob/main/docs/axes.md).
