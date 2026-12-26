---
title: "Egyptian — The Egyptologist"
permalink: /axis/egyptian/
description: >-
  The Egyptologist's desk: its shelves, instruments, CLI recipes and terminal setup.
---

> The Egyptologist — hieroglyphs to Coptic, one language across four millennia of script.

The Egyptian-Coptic continuum: the TLA corpora and word list (tla-hf, aes, aed), the Coptic lexicon with its egy-cop crosswalk, and Coptic Scriptorium.

**Main holdings** <span title="read live from the catalog">(largest first, as of 27 December 2026)</span>: AES (`aes`) · Coptic Scriptorium corpora (`coptic-scriptorium`) · Elephantine (`elephantine`) · Persons and Names of the Middle Kingdom and early New Kingdom (`pnm`) · Thesaurus Linguae Aegyptiae (`tla-hf`). The full table of sources is [below](#the-shelves).

New here? The [Quickstart]({{ '/quickstart/' | relative_url }}) sets up the library in minutes.

## Examples

{% include desk_examples/egyptian.md %}

## The desk's instruments

- **The hieroglyph-to-Coptic continuum:** the TLA corpora and word list
  (`tla-hf`, `aes`, `aed`), the Coptic lexicon with its egy-cop crosswalk
  (`ccl`), and Coptic Scriptorium (the complete Sahidic and Bohairic NT,
  gold-lemmatized).
- **The contact facet:** Coptic Scriptorium is the `--loans` shelf, with
  131K+ Greek loan tokens tagged — `search --loans grc` and
  `list coptic-scriptorium --loans` read them.
- **Alignment work:** Coptic Scriptorium supplies the two Coptic columns of
  the `nt` work.

## Working the egyptian desk

The generic desk surfaces — every desk answers to these, in working
order (enable once, sync, then query):

```
nabu enable egyptian               # first time: put this desk's shelves in this box's profile
nabu sync egyptian                 # fetch/refresh the desk's enabled members
nabu list --axis egyptian          # the shelf census, this desk only
nabu axis egyptian                 # the desk card: members, holdings, gold coverage
nabu search WORD --axis egyptian   # a query scoped to this desk's shelves
```

This desk's own surfaces:

```
nabu search ⲛⲟⲩⲧⲉ --lang cop --loans grc  # Coptic passages that carry a Greek loanword
nabu list coptic-scriptorium --loans grc  # the most loan-saturated Coptic documents
nabu align "MARK 2.3"                 # the Sahidic and Bohairic columns of the verse
nabu define ⲛⲟⲩⲧⲉ                     # the Coptic lexicon, following the egy-cop crosswalk
```


## Ask your model

With the [MCP server]({{ '/tools/#ask-your-model' | relative_url }}) connected, this desk answers conversational research questions. Each example ran live against this library:

- **“Search the Egyptian sentences for nfr.”** → `nabu_search nfr (lang: egy)` — AES hits in Egyptological transliteration (tomb inscriptions, offering lists) — ꜣ and ꜥ fold to a, so an ASCII query reaches them.

## The shelves

A source wears every desk it serves — these nineteen answer this desk. Holdings are read live from the catalog and dated; a shelf with nothing synced yet says so.

| Source | Name | Holds | License | Holdings <span title="read live from the catalog">(as of 27 December 2026)</span> |
|---|---|---|---|---|
| `aed` | AED — Ägyptische Wortliste (TLA/BBAW dictionary export) | dictionary | attribution | 35,052 entries |
| `aes` | AES — Ancient Egyptian Sentences (TLA/BBAW snapshot, January 2018) | texts | attribution | 26,011 docs / 202,426 passages |
| `ccl` | Comprehensive Coptic Lexicon v1.2 | dictionary | attribution | 11,284 entries |
| `coptic-scriptorium` | Coptic Scriptorium corpora | texts | nc | 502 docs / 74,778 passages |
| `drat` | DRAT — the Database of Ritual and Alchemical Texts (Egypt, 2000 BCE–1100 CE; version 1) | texts | attribution | 501 docs |
| `edubba-overlay` | Edubba didactic overlay | feature module | attribution | didactic overlay — course keywords and chapters on the sign cards |
| `elephantine` | Elephantine — the Berlin ERC papyri and ostraca database | papyri & ostraca | attribution | 15,539 docs / 69,350 passages |
| `jsesh-signs` | JSesh sign descriptions | feature module | attribution | hieroglyph sign data — variants, values and tags on the sign card |
| `kyprianos` | Kyprianos — the Würzburg database of ancient ritual texts and objects (Coptic magical papyri) | texts | attribution | 1,766 docs / 13,428 passages |
| `marcion-crum` | Crum's Coptic Dictionary | dictionary | attribution | 11,537 entries |
| `meroitic-griffith` | Meroitic inscriptions in Griffith's editions | inscriptions | attribution | 396 docs / 467 passages |
| `paths-colophons` | PAThs colophons — Coptic manuscript colophons with persons, places and roles tagged | texts | nc | 263 docs / 271 passages |
| `pathyris-topography` | Pathyris Topography Database | texts | attribution | 82 docs / 374 passages |
| `pnm` | Persons and Names of the Middle Kingdom and early New Kingdom | texts | attribution | 18,666 docs / 60,478 passages |
| `sheneset` | Sheneset — a TEI edition of the Nag Hammadi Codices | texts | attribution | 56 docs / 13,300 passages |
| `tla-hf` | Thesaurus Linguae Aegyptiae | texts | attribution | 6 docs / 59,524 passages |
| `ud` | Universal Dependencies treebanks | treebank | nc | 143 docs / 430,465 passages |
| `unikemet` | Unikemet — Unicode Egyptian Hieroglyph data (sign spine instrument) | feature module | open | Egyptian hieroglyph sign spine behind nabu char |
| `wiktionary-xmr` | Wiktionary Meroitic | dictionary | attribution | 53 entries |

**Languages on this desk** <span title="read live from the catalog">(live doc-or-entry counts as of 27 December 2026)</span>: `egy` 69,945 · `cop` 25,032 · `ger` 12,985 · `eng` 5,214 · `grc` 4,105 · `egy-Egyd` 1,483 · `arc` 1,216 · `ara` 967 · `xmr` 462 · `und` 168 … and 6 more (`nabu axis egyptian` lists all).

**Carried in by multilingual packs** (`ud` — whole-source members whose other languages ride along, as of 27 December 2026): `orv` 9 · `fi` 8 · `et` 6 · `pro` 6 · `oge` 5 … and 39 more (`nabu axis egyptian` lists all).

## Terminal setup

- **Coptic:** nabu strips nothing; install `font-noto-sans-coptic` (Coptic
  is LTR, so no bidi toggle).
- **Hieroglyphic TLA text:** display.md names no hieroglyph font — read it
  through the TLA transcription rather than expecting glyph rendering.

The full guidance, per script, is on the [display page](https://github.com/arvicco/nabu/blob/main/docs/display.md).

---

One of the [32 research desks]({{ '/axis/' | relative_url }}); the flat shelf map is [The Library]({{ '/library/' | relative_url }}) and the reasoning is [docs/axes.md](https://github.com/arvicco/nabu/blob/main/docs/axes.md).
