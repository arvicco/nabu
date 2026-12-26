---
title: "Classical — The Classicist"
permalink: /axis/classical/
description: >-
  The Classicist's desk: its shelves, instruments, CLI recipes and terminal setup.
---

> The Classicist — Greek and Latin letters read whole, Homer to the late grammarians.

The Greco-Roman literary lane: the Perseus canons and First1KGreek, Diorisis, LSJ and Lewis & Short, the grc/lat treebanks, and the Vulgate wearing its Latin-literature hat beside its scripture one.

**Main holdings**: Perseus Digital Library (`perseus-greek`, `perseus-latin`) · Open Greek and Latin (`first1k-greek`) · GLAUx (`glaux`) · digilibLT (`digiliblt`) · Corpus Córporum (`corpus-corporum`). The full table of sources is [below](#the-shelves).

New here? The [Quickstart]({{ '/quickstart/' | relative_url }}) sets up the library in minutes.

## Examples

{% include desk_examples/classical.md %}

## The desk's instruments

- **Gold-lemma languages:** grc and lat — the Perseus canons, First1KGreek,
  Diorisis, and the grc/lat PROIEL and UD treebanks. `search --lemma`,
  `vocab`, `formulas` and `cognates` are all at their richest here.
- **Dictionaries:** LSJ and Lewis & Short, both on the `lexica` shelf
  (`nabu define μῆνις`, `nabu define virtus`).
- **Alignment works:** `nt` (Greek NT, Vulgate, SBLGNT) and — through the
  LXX and the Vulgate — `ot` and `psalms`. The Classicist owns both
  LXX-side witnesses.
- **The meter layer:** 167,732 scanned verse lines ride the
  catalog as enrichments — Latin from Pedecerto's scansions, Greek from
  Hypotactic — so `search --meter H` filters hits to hexameters (codes:
  H hexameter, D distich, and the scanner's full repertoire), and a
  scanned line's `nabu show` carries its meter. *Iliad* 1.1 knows it is
  a hexameter.

## Working the classical desk

The generic desk surfaces — every desk answers to these, in working
order (enable once, sync, then query):

```
nabu enable classical               # first time: put this desk's shelves in this box's profile
nabu sync classical                 # fetch/refresh the desk's enabled members
nabu list --axis classical          # the shelf census, this desk only
nabu axis classical                 # the desk card: members, holdings, gold coverage
nabu search WORD --axis classical   # a query scoped to this desk's shelves
```

This desk's own surfaces:

```
nabu align "MARK 2.3"                 # the parallel-witness card, Greek NT beside the Vulgate
nabu search --meter H --lang lat      # metrical browse — every scanned Latin hexameter, corpus order
nabu search vesper --meter H --lang lat  # a text query filtered to hexameters (Catullus 62 opens the hits)
nabu parallels urn:cts:greekLit:tlg0012.tlg001.perseus-grc2:1.1  # intertext and reception off Iliad 1.1
nabu vocab urn:nabu:proiel:cic-off    # distinctive vocabulary of Cicero, De officiis
nabu formulas urn:cts:greekLit:tlg0012.tlg001.perseus-grc2  # Homer's repeated formulas, ranked by count x length
nabu search λόγος --near θεός --window 5 --lang grc  # collocation search, lemma- and elision-aware
nabu define μῆνις                     # LSJ and Lewis & Short on the lexica shelf
```


## Ask your model

With the [MCP server]({{ '/tools/#ask-your-model' | relative_url }}) connected, this desk answers conversational research questions. Each example ran live against this library:

- **“Who quotes the opening of the Iliad?”** → `nabu_parallels urn:cts:greekLit:tlg0012.tlg001.perseus-grc2:1.1` — The reception of μῆνιν ἄειδε across the library: Galen (De placitis), Aristotle's Ars Rhetorica, Sextus Empiricus (seven loci), Dio Chrysostom, a metrical handbook — each hit with the shared folded phrase as evidence and a urn to open.
- **“What does LSJ say about this word, with citations I can open?”** → `nabu_define λόγος (lang: grc)` — The LSJ entry with senses as structured text; citations of works this library holds carry resolved passage urns for nabu_show.

## The shelves

A source wears every desk it serves — these 72 answer this desk. Holdings are read live from the catalog and dated; a shelf with nothing synced yet says so.

| Source | Holds | License | Holdings <span title="read live from the catalog">(as of 26 December 2026)</span> |
|---|---|---|---|
| `abbott-smith` | dictionary | open | 5,896 entries |
| `aio` | inscriptions | attribution | 4,002 docs / 67,429 passages |
| `analecta-hymnica` | texts | open | 55 docs / 17,211 passages |
| `ashli` | texts | attribution | 931 docs / 2,042 passages |
| `bailly` | dictionary | nc | 110,624 entries |
| `cag-tei` | texts | attribution | 59 docs / 474,127 passages |
| `capitularia` | texts | nc | 414 docs / 18,645 passages |
| `cgpg` | texts | attribution | 232 docs / 18,701 passages |
| `ciham-liber` | texts | attribution | 4 docs / 3,788 passages |
| `cllg-freed` | texts | attribution | 6,290 docs / 1,258,099 passages |
| `cllg-sc` | texts | attribution | 366 docs / 94,713 passages |
| `comma` | texts | attribution | 200 docs / 97,216 passages |
| `corpus-corporum` | texts | nc | 5,263 docs / 902,214 passages |
| `corpus-thomisticum` | texts | research_private | 226 docs / 79,967 passages |
| `cremma-medii-aevi` | texts | attribution | 21 docs / 6,811 passages |
| `croala` | texts | attribution | 571 docs / 309,223 passages |
| `csel` | texts | attribution | 271 docs / 84,368 passages |
| `damos` | texts | nc | 5,890 docs / 14,421 passages |
| `dbbe` | texts | open | 20,728 docs / 91,942 passages |
| `dbbe-gold` | feature module | attribution | lemma layer — gold lemma, part of speech, morphology on Byzantine epigrams |
| `dfhg` | texts | attribution | 552 docs / 10,185 passages |
| `dge` | dictionary | nc | 64,373 entries |
| `digiliblt` | texts | attribution | 372 docs / 459,451 passages |
| `digiliblt-tei` | texts | nc | 19 docs / 2,524 passages |
| `diorisis` | texts | attribution | 767 docs / 516,505 passages |
| `dprr` | feature module | nc | person authority for the elite of the Roman Republic |
| `ducange` | dictionary | nc | 114,611 entries |
| `e-rara` | texts | research_private | 19,068 docs / 3,446,025 passages |
| `ennius` | texts | nc | 6 docs / 750 passages |
| `etrulab` | texts | attribution | 425 docs / 721 passages |
| `first1k-greek` | texts | attribution | 1,154 docs / 260,889 passages |
| `formulae-open` | texts | attribution | 5,170 docs / 5,287 passages |
| `georges` | dictionary | open | 54,831 entries |
| `glaux` | texts | attribution | 1,421 docs / 968,578 passages |
| `glossga` | dictionary | attribution | 82,033 entries |
| `glt` | texts | open | 725 docs / 186,442 passages |
| `htromance-latin` | texts | attribution | 27 docs / 8,812 passages |
| `hypotactic` | feature module | attribution | Greek metrical scansion annotated onto held verse |
| `ig-cyprus` | inscriptions | attribution | 982 docs / 1,680 passages |
| `ircyr` | texts | attribution | 5,342 docs / 15,209 passages |
| `irt` | texts | attribution | 3,285 docs / 10,465 passages |
| `josephus-latin` | texts | attribution | 35 docs / 3,526 passages |
| `lasla` | texts | nc | 242 docs / 95,974 passages |
| `latin-wordnet-circse` | dictionary | nc | 15,295 entries |
| `latin-wordnet-exeter` | dictionary | attribution | 74,787 entries |
| `lexica` | dictionary | attribution | 168,133 entries |
| `ligre` | feature module | attribution | Ancient Greek lemma bank — the Greek lemma spine |
| `lila` | feature module | attribution | Latin lemma bank — variant spellings behind nabu define |
| `linear-a-accounting` | texts | attribution | 1,418 docs / 2,376 passages |
| `matenagirk` | texts | attribution | 13 docs / 2,136 passages |
| `mqdq` | texts | attribution | 642 docs / 346,887 passages |
| `noscemus` | texts | attribution | 1,038 docs / 555,797 passages |
| `openmgh` | texts | attribution | 153 docs / 36,143 passages |
| `papygreek` | texts | attribution | 558 docs / 4,554 passages |
| `papyri-wl` | dictionary | attribution | 38,606 entries |
| `pdlrefwk` | dictionary | attribution | 70,080 entries |
| `pedecerto` | feature module | nc | Latin metrical scansion annotated onto held verse |
| `perseus-greek` | texts | attribution | 1,419 docs / 394,706 passages |
| `perseus-latin` | texts | attribution | 598 docs / 410,507 passages |
| `perseus-latin-treebank` | texts | attribution | 12 docs / 4,935 passages |
| `proiel` | treebank | nc | 12 docs / 51,621 passages |
| `pta` | texts | attribution | 113 docs / 8,778 passages |
| `sigla` | inscriptions | nc | 787 docs / 3,097 passages |
| `stepbible-lexicons` | dictionary | attribution | 22,717 entries |
| `suda-translations` | texts | nc | 27 docs / 31,341 passages |
| `ud` | treebank | nc | 143 docs / 430,465 passages |
| `usep` | texts | nc | 3,993 docs / 11,205 passages |
| `vulgate` | texts | open | 73 docs / 35,809 passages |
| `wellcome` | texts | open | 26,014 docs / 5,939,759 passages |
| `wiktionary-grc` | dictionary | attribution | 69,171 entries |
| `wiktionary-grk-pro` | dictionary | attribution | not synced yet |
| `wiktionary-la` | dictionary | attribution | 54,642 entries |

**Languages on this desk** <span title="read live from the catalog">(live doc-or-entry counts as of 26 December 2026)</span>: `grc` 567,503 · `lat` 390,061 · `eng` 55,326 · `fro` 24,248 · `hbo` 11,686 · `gmy` 5,890 · `fra` 4,657 · `deu` 2,953 · `ita` 1,921 · `lab` 787 … and 35 more (`nabu axis classical` lists all).

**Carried in by multilingual packs** (`ud` — whole-source members whose other languages ride along, as of 26 December 2026): `orv` 9 · `fi` 8 · `et` 6 · `pro` 6 · `oge` 5 … and 34 more (`nabu axis classical` lists all).

## Terminal setup

- **Polytonic Greek (grc):** nabu leaves it intact (a `monotonic` display
  mode is opt-in). Any font with polytonic coverage works; for uniform
  metrics across Greek, IAST and Cyrillic, fill iTerm2's non-ASCII slot
  with **Noto Sans Mono** at the same size as the ASCII font.
- **Latin (lat):** nothing special — the terminal's default font suffices.

The full guidance, per script, is on the [display page](https://github.com/arvicco/nabu/blob/main/docs/display.md).

---

One of the [32 research desks]({{ '/axis/' | relative_url }}); the flat shelf map is [The Library]({{ '/library/' | relative_url }}) and the reasoning is [docs/axes.md](https://github.com/arvicco/nabu/blob/main/docs/axes.md).
