---
title: "Romance — The Romanist"
permalink: /axis/romance/
description: >-
  The Romanist's desk: its shelves, instruments, CLI recipes and terminal setup.
---

> The Romanist — the Latin-to-vernacular continuum, charter Latin to Roland to the troubadours.

The Latin-to-vernacular continuum: CroALa's medieval and neo-Latin opens the desk; late-antique prose, the MGH critical editions, and the Old French treebanks and texts join as their shelves land.

The continuum is on the shelves end to end: **digilibLT**'s late-antique
secular prose (2nd–7th c.), **CroALa**'s Croatian Latin (a 976 CE charter
through the neo-Latin centuries, dual-tagged with `classical`), the
**openMGH** critical editions (the *SS rerum Germanicarum* first wave —
Einhard, Widukind, Adam of Bremen), **BFM**'s Old and Middle French from
the 842 *Serments de Strasbourg* onward, and the **UD Romance treebanks**
(Tuscan charters, Dante's Latin, Old French, Old Romanian) carrying the
gold annotation — four gold-lemma languages: `fro`, `frm`, `ro`, `ota`.

**Main holdings**: Base de français médiéval (`bfm`) · Biblia Medieval (`biblia-medieval`) · Cantigas Medievais Galego-Portuguesas (`cantigas`) · CTILC public-domain works slice (`ctilc`) · Théâtre Classique (`theatre-classique`) · Littré, Dictionnaire de la langue française (`littre`). The full table of sources is [below](#the-shelves).

New here? The [Quickstart]({{ '/quickstart/' | relative_url }}) sets up the library in minutes.

## Examples

{% include desk_examples/romance.md %}

## The desk's instruments

No desk-specific instruments curated yet — the generic surfaces below apply.

## Working the romance desk

The generic desk surfaces — every desk answers to these, in working
order (enable once, sync, then query):

```
nabu enable romance               # first time: put this desk's shelves in this box's profile
nabu sync romance                 # fetch/refresh the desk's enabled members
nabu list --axis romance          # the shelf census, this desk only
nabu axis romance                 # the desk card: members, holdings, gold coverage
nabu search WORD --axis romance   # a query scoped to this desk's shelves
```

This desk's own surfaces:

```
nabu search chevalier --lang fro      # Old French across BFM — Erec's chevalier at the head of the hits
nabu search ragusa --source croala    # Filelfo's 1470 Ragusaeis and Palmotić's carmina — Dubrovnik in Latin verse
nabu search --lemma miles --lang lat --axis romance  # lemma search on the desk's Latin — digilibLT answers at an honest [silver] tag; --gold-only narrows to the treebanks
```


## Ask your model

With the [MCP server]({{ '/tools/#ask-your-model' | relative_url }}) connected, this desk answers conversational research questions. Each example ran live against this library:

- **“Who sang of Ragusa in Latin?”** → `nabu_search ragusa (lang: lat)` — Croatian Latin verse from the CroALa shelf (live-verified 2026-07-25): Filelfo's 1470 Ragusaeis (AFFECTUS RAGVSA TVAE CLARISSIMA LAVDI) and Palmotić's carmina — the medieval-Latin edge of the continuum, positionally cited (d1.d2.l198) for nabu_show.

## The shelves

A source wears every desk it serves — these 80 answer this desk. Holdings are read live from the catalog and dated; a shelf with nothing synced yet says so.

| Source | Name | Holds | License | Holdings <span title="read live from the catalog">(as of 2 January 2027)</span> |
|---|---|---|---|---|
| `alim` | ALIM — Archivio della Latinità Italiana del Medioevo | texts | nc | 7,405 docs / 343,592 passages |
| `analecta-hymnica` | Analecta Hymnica Medii Aevi, Bd. 1–55 | texts | open | 55 docs / 17,211 passages |
| `aranese` | ES-OC Parallel Corpus | texts | attribution | 2 docs / 839,816 passages |
| `bdcamoes` | BDCamões | texts | attribution | 127 docs / 69,812 passages |
| `bfm` | Base de français médiéval | texts | attribution | 219 docs / 334,530 passages |
| `biblia-medieval` | Biblia Medieval — paleographic transcriptions of the medieval Castilian Bibles, verse-aligned | texts | attribution | 456 docs / 215,662 passages |
| `bim-sahcoba` | BIM/SAHCOBA — Syntactically Annotated Historical Corpus in Basque (HiTZ, University of the Basque Country) | texts | attribution | 15 docs / 19,361 passages |
| `bomm` | BOMM — the accounts of the consuls of Montferrand (1273–1319), lemmatised Old Occitan | texts | attribution | 8 docs / 2,298 passages |
| `ca-wikisource` | Catalan Wikisource | texts | attribution | 814 docs / 7,766 passages |
| `cantigas` | Cantigas Medievais Galego-Portuguesas | texts | attribution | 1,682 docs / 34,162 passages |
| `cantus` | Cantus Database | texts | nc | 156,519 docs / 156,519 passages |
| `cao` | CAO — Corpus dell'antico occitano: diplomatic editions of the troubadour chansonniers | texts | attribution | 25 docs / 9,082 passages |
| `capitularia` | Capitularia — the edition of the Frankish capitularies (Cologne): the Boretius–Krause text and the manuscript transcriptions | texts | nc | 414 docs / 18,645 passages |
| `castilian-htr` | Late medieval Castilian HTR ground truth | texts | nc | 31 docs / 29,075 passages |
| `ciham-fabliaux` | CIHAM-HTR Fabliaux | texts | attribution | 5 docs / 2,070 passages |
| `ciham-liber` | CIHAM-HTR Liber | texts | attribution | 4 docs / 3,788 passages |
| `cometa` | COMETA — Corpus de l'occitan médiéval comparatif et annoté: Provence et Languedoc (Wiedner) | texts | attribution | 17 docs / 50,101 passages |
| `comma` | CoMMA — HTR of medieval Latin and Old French manuscripts (declared sample) | texts | attribution | 200 docs / 97,216 passages |
| `corpus-corporum` | Corpus Córporum | texts | nc | 5,263 docs / 902,955 passages |
| `corpus-thomisticum` | Corpus Thomisticum — the complete works of Thomas Aquinas (Enrique Alarcón's edition) | texts | research_private | 226 docs / 79,967 passages |
| `cremma-medieval` | CREMMA Medieval — Old French manuscript transcriptions, 13th–15th c. (CremmaLab) | texts | attribution | 14 docs / 22,843 passages |
| `cremma-medii-aevi` | CREMMA Medii Aevi — Latin manuscript transcriptions, 12th–16th c. | texts | attribution | 21 docs / 6,811 passages |
| `croala` | Croatiae auctores Latini | texts · [print tier]({{ '/library/' | relative_url }}#the-two-tiers) | attribution | 571 docs / 309,223 passages |
| `ctilc` | CTILC public-domain works slice | texts | attribution | 967 docs / 256,685 passages |
| `cv-sardinian` | Common Voice Sardinian sentence text | texts | open | 1 docs / 5,237 passages |
| `derom` | DÉRom | dictionary | nc | 233 entries |
| `digiliblt` | digilibLT — Biblioteca digitale di testi latini tardoantichi (CIRCSE CoNLL-U) | texts | attribution | 372 docs / 459,451 passages |
| `digiliblt-tei` | digilibLT | texts | nc | 19 docs / 2,524 passages |
| `diplomatarium-norvegicum` | Diplomatarium Norvegicum — the medieval Norwegian charters and letters, volumes I–XXIII | texts | attribution | 15,359 docs / 25,401 passages |
| `disco` | DISCO — Diachronic Spanish Sonnet Corpus (Ruiz Fabo et al., v5.0) | texts | attribution | 1,215 docs / 4,527 passages |
| `divinum-officium` | Divinum Officium — the Tridentine Latin Office and Mass (Breviarium and Missale Romanum) | texts | open | 4,003 docs / 26,381 passages |
| `ducange` | Du Cange, Glossarium mediae et infimae latinitatis | dictionary | nc | 114,611 entries |
| `e-ndp` | e-NDP — the chapter registers of Notre-Dame of Paris, 1326–1504 (PAGE ground truth) | texts | attribution | 25 docs / 33,767 passages |
| `e-rara` | e-rara — pre-1800 Latin and Greek prints from Swiss libraries, OCR full text (ETH Library Zurich) | texts · [print tier]({{ '/library/' | relative_url }}#the-two-tiers) | research_private | 19,068 docs / 3,446,025 passages |
| `formulae-open` | Formulae | texts | attribution | 5,170 docs / 5,287 passages |
| `freem` | FreEM LPM | texts | nc | 103 docs / 150,521 passages |
| `gallicorpora-incunabula` | Gallicorpora | texts | attribution | 13 docs / 7,607 passages |
| `gallicorpora-manuscripts` | Gallicorpora | texts | attribution | 11 docs / 5,937 passages |
| `geste` | Geste — un corpus de chansons de geste (dir. J.-B. Camps) | texts | attribution | 33 docs / 40,993 passages |
| `gregobase` | GregoBase — a database of Gregorian scores (gregobase.selapa.net) | texts | open | 18,422 docs / 20,810 passages |
| `hab-edoc` | Herzog August Bibliothek Wolfenbüttel | texts · [print tier]({{ '/library/' | relative_url }}#the-two-tiers) | attribution | 1,050 docs / 37,229 passages |
| `hrcak-marulana` | Colloquia Maruliana | texts | attribution | 644 docs / 9,757 passages |
| `htromance-french` | HTRomance | texts | attribution | 33 docs / 10,430 passages |
| `htromance-italian` | HTRomance | texts | attribution | 11 docs / 2,956 passages |
| `htromance-latin` | HTRomance | texts | attribution | 27 docs / 8,812 passages |
| `htromance-spain` | HTRomance | texts | attribution | 15 docs / 4,499 passages |
| `iforal` | iForal — Portuguese royal charters (forais) in Latin and Portuguese, 1217–1491, line transcriptions | texts | attribution | 67 docs / 8,009 passages |
| `it-wikisource` | Italian Wikisource | texts | attribution | 7,096 docs / 81,443 passages |
| `josephus-latin` | The Latin Josephus | texts | attribution | 35 docs / 3,526 passages |
| `koenigsfelden` | Königsfelden | texts | attribution | 1,099 docs / 59,414 passages |
| `littre` | Littré, Dictionnaire de la langue française | dictionary | attribution | 78,483 entries |
| `llct1` | LLCT1 — Late Latin Charter Treebank 1 (Korkiakangas; Zenodo 3633607, v1.2) | treebank | attribution | 519 docs / 9,227 passages |
| `lo-congres` | Lo Congrès Occitan news corpus | texts | attribution | 12 docs / 10,304 passages |
| `mazarinades` | Mazarinades — the Antonomaz corpus of Fronde pamphlets (1648–1653) | texts · [print tier]({{ '/library/' | relative_url }}#the-two-tiers) | attribution | 3,067 docs / 40,883 passages |
| `mcvf-ppchf` | MCVF 2.0 and PPCHF 1.0 | texts | nc | 40 docs / 80,348 passages |
| `meloniromance` | Meloni et al. 2021 Romance cognate sets | cognacy dataset | attribution | 5,419 entries |
| `memis` | MEMIS — Epigraphic corpus of Medieval and Early Modern inscriptions in Slovenia 1.0 (Pobežin, ZRC SAZU) | inscriptions | attribution | 51 docs / 473 passages |
| `nb-no` | Nasjonalbiblioteket | texts · [print tier]({{ '/library/' | relative_url }}#the-two-tiers) | open | 9 docs / 3,940 passages |
| `noscemus` | NOSCEMUS Digital Sourcebook | texts · [print tier]({{ '/library/' | relative_url }}#the-two-tiers) | attribution | 1,038 docs / 555,797 passages |
| `openmgh` | openMGH — Monumenta Germaniae Historica editions (MGH / BSB, digital MGH) | texts | attribution | 153 docs / 36,143 passages |
| `osta` | OSTA — Old Spanish Textual Archive (Hispanic Seminary of Medieval Studies) | texts | nc | 758 docs / 113,937 passages |
| `pleias-french-books` | French Public Domain Books | texts · [print tier]({{ '/library/' | relative_url }}#the-two-tiers) | open | 6,477 docs / 1,107,938 passages |
| `pmh` | Portugaliae Monumenta Historica | texts | open | 1 docs / 976 passages |
| `saenkoromance` | Saenko 2015 annotated Swadesh wordlists for the Romance group | dictionary | attribution | 465 entries |
| `salom` | Şalom Ladino articles text corpus | texts | attribution | 1 docs / 10,685 passages |
| `sdhk` | SDHK medieval charters | texts | attribution | 12,169 docs / 150,522 passages |
| `socinian-letters` | Die sozinianischen Briefwechsel | texts | attribution | 1,869 docs / 18,067 passages |
| `theatre-classique` | Théâtre Classique | texts · [print tier]({{ '/library/' | relative_url }}#the-two-tiers) | nc | 1,939 docs / 1,601,085 passages |
| `transcriboquest-2025` | TranscriboQuest 2025 — medieval vernacular religious manuscripts, 11th–15th c. | texts | attribution | 7 docs / 1,272 passages |
| `typikon-bible` | typikon.info Bible layer | texts | attribution | 229 docs / 105,698 passages |
| `ud` | Universal Dependencies treebanks | treebank | nc | 143 docs / 430,465 passages |
| `wellcome` | Wellcome Collection | texts · [print tier]({{ '/library/' | relative_url }}#the-two-tiers) | open | 26,014 docs / 5,939,759 passages |
| `wiktionary-ca` | Wiktionary Catalan | dictionary | attribution | 198,685 entries |
| `wiktionary-eu` | Wiktionary Basque | dictionary | attribution | 18,747 entries |
| `wiktionary-frm` | Wiktionary Middle French | dictionary | attribution | 4,956 entries |
| `wiktionary-fro` | Wiktionary Old French | dictionary | attribution | 9,280 entries |
| `wiktionary-mxi` | Wiktionary Mozarabic | dictionary | attribution | 75 entries |
| `wiktionary-oc` | Wiktionary Occitan | dictionary | attribution | 7,521 entries |
| `wiktionary-osp` | Wiktionary Old Spanish | dictionary | attribution | 1,501 entries |
| `wiktionary-pro` | Wiktionary Old Occitan | dictionary | attribution | 695 entries |

**Languages on this desk** <span title="read live from the catalog">(live doc-or-entry counts as of 2 January 2027)</span>: `lat` 335,317 · `cat` 200,466 · `fra` 94,480 · `fro` 33,849 · `eus` 18,747 · `eng` 9,848 · `no` 8,380 · `ita` 8,216 · `oci` 7,530 · `frm` 5,066 … and 60 more (`nabu axis romance` lists all).

**Carried in by multilingual packs** (`ud` — whole-source members whose other languages ride along, as of 2 January 2027): `orv` 9 · `fi` 8 · `et` 6 · `ota` 5 · `lzh` 4 … and 35 more (`nabu axis romance` lists all).

---

One of the [32 research desks]({{ '/axis/' | relative_url }}); the flat shelf map is [The Library]({{ '/library/' | relative_url }}) and the reasoning is [docs/axes.md](https://github.com/arvicco/nabu/blob/main/docs/axes.md).
