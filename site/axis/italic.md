---
title: "Italic — The Italicist"
permalink: /axis/italic/
description: >-
  The Italicist's desk: its shelves, instruments, CLI recipes and terminal setup.
---

> The Italicist — the languages of pre-Roman Italy, Oscan to Etruscan to Raetic.

The Sabellic, Etruscan, Venetic and Raetic epigraphic shelves (CEIPoM, ItAnt, the Etruscan editions, TIR), Lepontic at the Celtic border, I.Sicily's island mix, and the Sabellic-to-Latin loan lane.

**Main holdings** <span title="read live from the catalog">(largest first, as of 30 December 2026)</span>: I.Sicily (`isicily`) · OpenEtruscan (`open-etruscan`) · CEIPoM (`ceipom`) · Corpus ItAnt (`itant`) · Larth ETP glossary (`larth-etp`). The full table of sources is [below](#the-shelves).

New here? The [Quickstart]({{ '/quickstart/' | relative_url }}) sets up the library in minutes.

## Examples

{% include desk_examples/italic.md %}

## The desk's instruments

- **The languages of pre-Roman Italy:** Sabellic — Oscan, Umbrian,
  Faliscan (CEIPoM), Etruscan (open-etruscan, larth-etp), Venetic and
  Raetic (TIR, ItAnt), Lepontic at the Celtic border, I.Sicily's island mix.
- **The equivalence tier:** CEIPoM's scholar-curated Classical-Latin keys
  sit on the pre-Roman passages — `search --lemma precor` reaches the
  Iguvine Tables' `pesnimu`, tagged `[equivalence]` (never counted as
  attestation; `--gold-only` excludes it).
- **Etymology:** the Sabellic-to-Latin loan lane (`sabellic-loans`) and the
  Proto-Italic reconstructions reachable through `nabu etym`.

## Working the italic desk

The generic desk surfaces — every desk answers to these, in working
order (enable once, sync, then query):

```
nabu enable italic               # first time: put this desk's shelves in this box's profile
nabu sync italic                 # fetch/refresh the desk's enabled members
nabu list --axis italic          # the shelf census, this desk only
nabu axis italic                 # the desk card: members, holdings, gold coverage
nabu search WORD --axis italic   # a query scoped to this desk's shelves
```

This desk's own surfaces:

```
nabu search --lemma precor --axis italic  # the CEIPoM equivalence key onto the Iguvine Tables
nabu etym rufus                       # the Sabellic-loan etymon chain (Old Italic headwords)
nabu search tular --axis italic       # the Etruscan boundary stones — tular raśnal
nabu define "*deiwos"                 # a Proto-Italic reconstruction, with its attested reflexes
```


## Ask your model

With the [MCP server]({{ '/tools/#ask-your-model' | relative_url }}) connected, this desk answers conversational research questions. Each example ran live against this library:

- **“Etruscan inscriptions naming Larth?”** → `nabu_search larth (lang: ett)` — CIE 1772 with both faces of the stone transcribed — the Tyrsenian shelves answer alongside the Sabellic ones on this desk.

## The shelves

A source wears every desk it serves — these twenty-four answer this desk. Holdings are read live from the catalog and dated; a shelf with nothing synced yet says so.

| Source | Name | Holds | License | Holdings <span title="read live from the catalog">(as of 30 December 2026)</span> |
|---|---|---|---|---|
| `burman-concordance` | Burman | feature module | open | concordance crosswalk between the Italic inscription editions |
| `ceipom` | CEIPoM — Corpus of the Epigraphy of the Italian Peninsula in the 1st Millennium BCE (Pitts, KU Leuven; Zenodo v1.3) | inscriptions | attribution | 3,871 docs / 5,303 passages |
| `etruscan-loans` | Etruscan → Latin loans | dictionary | attribution | 199 entries |
| `isicily` | I.Sicily — the inscriptions of ancient Sicily (Prag, Oxford / ERC Crossreads) | inscriptions | attribution | 6,784 docs / 18,056 passages |
| `itant` | Corpus ItAnt | inscriptions | nc | 1,160 docs / 1,283 passages |
| `larth-etp` | Larth ETP glossary | dictionary | attribution | 1,122 entries |
| `lexicon-itant` | Lexicon ItAnt — the languages of ancient Italy (DigItAnt, CNR-ILC/UniFI; OntoLex-Lemon) | dictionary | nc | 809 entries |
| `lexlep` | Lexicon Leponticum | inscriptions | nc | 494 docs / 570 passages |
| `lexlep-characters` | Lexicon Leponticum | feature module | nc | Lepontic letters — names, sounds and alphabet order on the sign card |
| `lexlep-words` | Lexicon Leponticum | dictionary | nc | 831 entries |
| `open-etruscan` | OpenEtruscan — Etruscan Machine Learning Corpus (Zenodo 20075836) | inscriptions | attribution | 8,047 docs / 8,047 passages |
| `sabellic-loans` | Sabellic → Latin loans | dictionary | attribution | 85 entries |
| `tir` | Thesaurus Inscriptionum Raeticarum | inscriptions | nc | 389 docs / 434 passages |
| `tir-characters` | Thesaurus Inscriptionum Raeticarum | feature module | nc | Raetic letters — names, sounds and alphabet order on the sign card |
| `tir-words` | Thesaurus Inscriptionum Raeticarum | dictionary | nc | 165 entries |
| `ud` | Universal Dependencies treebanks | treebank | nc | 143 docs / 430,465 passages |
| `wiktionary-cms` | Wiktionary Messapic | dictionary | attribution | 14 entries |
| `wiktionary-osc` | Wiktionary Oscan | dictionary | attribution | 299 entries |
| `wiktionary-recon` | Wiktionary reconstructions + attested Celtic, Italic, Etruscan, Old Japanese and Chinese | dictionary | attribution | 376,415 entries |
| `wiktionary-spx` | Wiktionary South Picene | dictionary | attribution | 54 entries |
| `wiktionary-xfa` | Wiktionary Faliscan | dictionary | attribution | 117 entries |
| `wiktionary-xlp` | Wiktionary Lepontic | dictionary | attribution | 20 entries |
| `wiktionary-xly` | Wiktionary Elymian | dictionary | attribution | 8 entries |
| `wiktionary-xve` | Wiktionary Venetic | dictionary | attribution | 18 entries |

Private research materials are not listed.

**Languages on this desk** <span title="read live from the catalog">(live doc-or-entry counts as of 30 December 2026)</span>: `ett` 8,087 · `eng` 3,329 · `grc` 3,228 · `lat` 2,676 · `osc` 1,672 · `xlp` 857 · `ita` 709 · `xum` 687 · `xfa` 609 · `cms` 605 … and 21 more (`nabu axis italic` lists all).

**Carried in by multilingual packs** (`ud`, `wiktionary-recon` — whole-source members whose other languages ride along, as of 30 December 2026): `zho` 327,296 · `xcl` 8,544 · `sga` 6,691 · `gem-pro` 5,749 · `gmw-pro` 5,578 … and 57 more (`nabu axis italic` lists all).

## Terminal setup

- **Old Italic (osc/xum):** the inscription text is stored in Latin
  transliteration (the language tags, e.g. `osc-Ital-x-oscetr`, name the
  alphabet). The U+10300 block itself appears only in the sabellic-loans
  etymon headwords (𐌓𐌖𐌚𐌓𐌉𐌉𐌔) — install `font-noto-sans-old-italic` to
  read those.

The full guidance, per script, is on the [display page](https://github.com/arvicco/nabu/blob/main/docs/display.md).

---

One of the [32 research desks]({{ '/axis/' | relative_url }}); the flat shelf map is [The Library]({{ '/library/' | relative_url }}) and the reasoning is [docs/axes.md](https://github.com/arvicco/nabu/blob/main/docs/axes.md).
