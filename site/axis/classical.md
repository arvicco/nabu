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

A source wears every desk it serves — these 74 answer this desk. Holdings are read live from the catalog and dated; a shelf with nothing synced yet says so.

| Source | Name | Holds | License | Holdings <span title="read live from the catalog">(as of 2 January 2027)</span> |
|---|---|---|---|---|
| `abbott-smith` | Abbott-Smith, A Manual Greek Lexicon of the New Testament | dictionary | open | 5,896 entries |
| `aio` | AIO — Attic Inscriptions Online (British School at Athens) | inscriptions | attribution | 4,002 docs / 67,429 passages |
| `analecta-hymnica` | Analecta Hymnica Medii Aevi, Bd. 1–55 | texts | open | 55 docs / 17,211 passages |
| `ashli` | AshLI — Ashmolean Latin Inscriptions (Alison E. Cooley, University of Warwick) | texts | attribution | 931 docs / 2,042 passages |
| `bailly` | Bailly, Dictionnaire grec-français | dictionary | nc | 110,624 entries |
| `cag-tei` | CAG-TEI — the Commentaria in Aristotelem Graeca in TEI (Nagoya University / Humanitext) | texts | attribution | 59 docs / 474,127 passages |
| `capitularia` | Capitularia — the edition of the Frankish capitularies (Cologne): the Boretius–Krause text and the manuscript transcriptions | texts | nc | 414 docs / 18,645 passages |
| `cgpg` | CGPG — Calfa/GREgORI Patrologia Graeca (OCR, lemmatized) | texts | attribution | 232 docs / 18,701 passages |
| `ciham-liber` | CIHAM-HTR Liber | texts | attribution | 4 docs / 3,788 passages |
| `cllg-freed` | CLLG Freed Corpus | texts | attribution | 6,290 docs / 1,279,087 passages |
| `cllg-sc` | CLLG Sources Chrétiennes | texts | attribution | 366 docs / 94,713 passages |
| `comma` | CoMMA — HTR of medieval Latin and Old French manuscripts (declared sample) | texts | attribution | 200 docs / 97,216 passages |
| `corpus-corporum` | Corpus Córporum | texts | nc | 5,263 docs / 902,955 passages |
| `corpus-thomisticum` | Corpus Thomisticum — the complete works of Thomas Aquinas (Enrique Alarcón's edition) | texts | research_private | 226 docs / 79,967 passages |
| `cremma-medii-aevi` | CREMMA Medii Aevi — Latin manuscript transcriptions, 12th–16th c. | texts | attribution | 21 docs / 6,811 passages |
| `croala` | Croatiae auctores Latini | texts · [print tier]({{ '/library/' | relative_url }}#the-two-tiers) | attribution | 571 docs / 309,223 passages |
| `csel` | Open Greek and Latin | texts | attribution | 271 docs / 84,368 passages |
| `damos` | DĀMOS | texts | nc | 5,890 docs / 14,421 passages |
| `dbbe` | Database of Byzantine Book Epigrams | texts | open | 20,728 docs / 91,942 passages |
| `dbbe-gold` | DBBE linguistic gold standard | feature module | attribution | lemma layer — gold lemma, part of speech, morphology on Byzantine epigrams |
| `dfhg` | Digital Fragmenta Historicorum Graecorum | texts | attribution | 552 docs / 10,185 passages |
| `dge` | Diccionario Griego-Español | dictionary | nc | 64,373 entries |
| `digiliblt` | digilibLT — Biblioteca digitale di testi latini tardoantichi (CIRCSE CoNLL-U) | texts | attribution | 372 docs / 459,451 passages |
| `digiliblt-tei` | digilibLT | texts | nc | 19 docs / 2,524 passages |
| `diorisis` | Diorisis Ancient Greek Corpus | texts | attribution | 767 docs / 516,505 passages |
| `dprr` | DPRR — Digital Prosopography of the Roman Republic (person authority) | feature module | nc | person authority for the elite of the Roman Republic |
| `ducange` | Du Cange, Glossarium mediae et infimae latinitatis | dictionary | nc | 114,611 entries |
| `e-rara` | e-rara — pre-1800 Latin and Greek prints from Swiss libraries, OCR full text (ETH Library Zurich) | texts · [print tier]({{ '/library/' | relative_url }}#the-two-tiers) | research_private | 19,068 docs / 3,446,025 passages |
| `ennius` | Quintus Ennius opera omnia | texts | nc | 6 docs / 750 passages |
| `etrulab` | EtruLab Pilot Corpus | texts | attribution | 425 docs / 721 passages |
| `first1k-greek` | Open Greek and Latin | texts | attribution | 1,163 docs / 274,515 passages |
| `formulae-open` | Formulae | texts | attribution | 5,170 docs / 5,287 passages |
| `georges` | Georges, Ausführliches lateinisch-deutsches Handwörterbuch | dictionary | open | 54,831 entries |
| `glaux` | GLAUx — the Greek Language Automated (Keersmaekers) | texts | attribution | 1,421 docs / 968,578 passages |
| `glossga` | Glossarium Græco-Arabicum | dictionary | attribution | 82,033 entries |
| `glt` | GLT — Greek Orthodox Liturgical Texts (glt.goarch.org): the Byzantine service books in Greek | texts | open | 725 docs / 186,442 passages |
| `htromance-latin` | HTRomance | texts | attribution | 27 docs / 8,812 passages |
| `hypotactic` | Hypotactic — Greek metrical scansions (D. Chamberlain) | feature module | attribution | Greek metrical scansion annotated onto held verse |
| `ig-cyprus` | IG XV 1,1 | inscriptions | attribution | 982 docs / 1,680 passages |
| `iospe` | IOSPE³ — Ancient Inscriptions of the Northern Black Sea, third edition (King's College London and the Institute for the History of Material Culture, St Petersburg) | texts | attribution | 3,462 docs / 7,600 passages |
| `ircyr` | IRCyr2020 | texts | attribution | 5,342 docs / 15,209 passages |
| `irt` | IRT2021 | texts | attribution | 3,285 docs / 10,465 passages |
| `josephus-latin` | The Latin Josephus | texts | attribution | 35 docs / 3,526 passages |
| `lasla` | LASLA — Latin corpus of the Laboratoire d'Analyse Statistique des Langues Anciennes (Liège), CIRCSE LiLa-linked CoNLL-U release | texts | nc | 242 docs / 95,974 passages |
| `latin-wordnet-circse` | Latin WordNet | dictionary | nc | 15,295 entries |
| `latin-wordnet-exeter` | Latin WordNet 2.0 | dictionary | attribution | 74,787 entries |
| `lexica` | Perseus Lexica | dictionary | attribution | 168,133 entries |
| `ligre` | LiGre Lemma Bank | feature module | attribution | Ancient Greek lemma bank — the Greek lemma spine |
| `lila` | LiLa Lemma Bank | feature module | attribution | Latin lemma bank — variant spellings behind nabu define |
| `linear-a-accounting` | An accounting edition of the Linear A administrative documents | texts | attribution | 1,418 docs / 2,376 passages |
| `matenagirk` | Digital Matenagirk Hayots | texts | attribution | 13 docs / 2,136 passages |
| `mqdq` | Musisque Deoque | texts | attribution | 642 docs / 346,887 passages |
| `noscemus` | NOSCEMUS Digital Sourcebook | texts · [print tier]({{ '/library/' | relative_url }}#the-two-tiers) | attribution | 1,038 docs / 555,797 passages |
| `openmgh` | openMGH — Monumenta Germaniae Historica editions (MGH / BSB, digital MGH) | texts | attribution | 153 docs / 36,143 passages |
| `papygreek` | PapyGreek Treebanks | texts | attribution | 558 docs / 4,554 passages |
| `papyri-wl` | Papyri-Wörterlisten | dictionary | attribution | 38,606 entries |
| `pdlrefwk` | Perseus reference works | dictionary | attribution | 70,080 entries |
| `pedecerto` | Pedecerto — Digital Latin Metre (Udine/Ca' Foscari): hexameter + verse scansions | feature module | nc | Latin metrical scansion annotated onto held verse |
| `perseus-greek` | Perseus Digital Library | texts | attribution | 1,561 docs / 416,026 passages |
| `perseus-latin` | Perseus Digital Library | texts | attribution | 673 docs / 512,506 passages |
| `perseus-latin-treebank` | Latin Dependency Treebank 2.1 | texts | attribution | 12 docs / 4,935 passages |
| `proiel` | PROIEL Treebank | treebank | nc | 12 docs / 51,621 passages |
| `pta` | Patristic Text Archive | texts | attribution | 113 docs / 8,778 passages |
| `sigla` | SigLA — The Signs of Linear A: a paleographical database (Salgarella & Castellan) | inscriptions | nc | 787 docs / 3,097 passages |
| `stepbible-lexicons` | TBESH + TBESG | dictionary | attribution | 22,717 entries |
| `suda-translations` | Suda On Line | texts | nc | 27 docs / 31,341 passages |
| `telamon` | Telamon — the ancient Greek inscriptions of Bulgaria (IGBulg, ed. G. Mihailov; re-encoded by the Telamon project, Sofia University) | texts | nc | 293 docs / 1,030 passages |
| `ud` | Universal Dependencies treebanks | treebank | nc | 143 docs / 430,465 passages |
| `usep` | USEP — the U.S. Epigraphy Project (Brown University Library) | texts | nc | 3,993 docs / 11,205 passages |
| `vulgate` | Biblia Sacra Vulgata Clementina | texts | open | 73 docs / 35,809 passages |
| `wellcome` | Wellcome Collection | texts · [print tier]({{ '/library/' | relative_url }}#the-two-tiers) | open | 26,014 docs / 5,939,759 passages |
| `wiktionary-grc` | Wiktionary Ancient Greek | dictionary | attribution | 69,171 entries |
| `wiktionary-grk-pro` | Wiktionary Proto-Hellenic | dictionary | attribution | 253 entries |
| `wiktionary-la` | Wiktionary Latin | dictionary | attribution | 54,642 entries |

**Languages on this desk** <span title="read live from the catalog">(live doc-or-entry counts as of 2 January 2027)</span>: `grc` 569,291 · `lat` 390,072 · `eng` 56,503 · `fro` 24,248 · `hbo` 11,686 · `gmy` 5,890 · `fra` 4,657 · `deu` 2,953 · `ita` 1,921 · `rus` 946 … and 38 more (`nabu axis classical` lists all).

**Carried in by multilingual packs** (`ud` — whole-source members whose other languages ride along, as of 2 January 2027): `orv` 9 · `fi` 8 · `et` 6 · `pro` 6 · `oge` 5 … and 34 more (`nabu axis classical` lists all).

## Terminal setup

- **Polytonic Greek (grc):** nabu leaves it intact (a `monotonic` display
  mode is opt-in). Any font with polytonic coverage works; for uniform
  metrics across Greek, IAST and Cyrillic, fill iTerm2's non-ASCII slot
  with **Noto Sans Mono** at the same size as the ASCII font.
- **Latin (lat):** nothing special — the terminal's default font suffices.

The full guidance, per script, is on the [display page](https://github.com/arvicco/nabu/blob/main/docs/display.md).

---

One of the [32 research desks]({{ '/axis/' | relative_url }}); the flat shelf map is [The Library]({{ '/library/' | relative_url }}) and the reasoning is [docs/axes.md](https://github.com/arvicco/nabu/blob/main/docs/axes.md).
