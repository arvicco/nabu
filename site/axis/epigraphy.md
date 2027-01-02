---
title: "Epigraphy — The Papyrologist-Epigraphist"
permalink: /axis/epigraphy/
description: >-
  The Papyrologist-Epigraphist's desk: its shelves, instruments, CLI recipes and terminal setup.
---

> The Papyrologist-Epigraphist — reads what survives on stone, sherd, papyrus and tablet, lacunae and all.

Documentary corpora at the artifact grain: papyri, the Latin/Greek and Levantine and Sicilian inscription databases, the Continental Celtic, Italic and Tyrsenian editions, ogham stones, Hittite tablets — the shelves where fragment search and findspots earn their keep.

**Main holdings** <span title="read live from the catalog">(largest first, as of 2 January 2027)</span>: Papyri.info (`papyri-ddbdp`) · EDR (`edr`) · EDCS (`edcs`) · TLHdig (`tlhdig`) · EDH (`edh`). The full table of sources is [below](#the-shelves).

New here? The [Quickstart]({{ '/quickstart/' | relative_url }}) sets up the library in minutes.

## Examples

{% include desk_examples/epigraphy.md %}

## The desk's instruments

- **Documentary corpora at the artifact grain:** papyri (papyri-ddbdp),
  the Latin inscriptions of the Empire (EDH, with genre/province/material
  facets), the Continental Celtic (RIIG), Italic (ItAnt, CEIPoM), Etruscan
  and Raetic (TIR) editions, ogham stones, Hittite tablets (TLHdig), and
  the Levant (IIP).
- **The fragment desk:** the `--fuzzy` trigram index covers the documentary
  shelves — **papyri-ddbdp, EDH, EDR, Elephantine, ORACC and
  open-etruscan** (4.0M passages as of 16 October 2026). The other
  epigraphic shelves (RIIG, ogham, ItAnt, Rundata…) are searched with
  plain `search --axis epigraphy`.
- **The timeline desk:** 1,426,438 documents carry a date or place (as
  of 16 October 2026 — CDLI's tablets, the Korean and Japanese waves,
  the Heidelberg inscriptions and the papyri foremost), so
  `--from/--to`, `--century` and `--place` scope
  the stones and sherds by when and where. EDH's genre facets
  (`--type/--province/--material`) live.
- **The gazetteer:** `nabu place NAME` resolves a findspot
  against the Pleiades gazetteer (42,404 places in a derived index —
  millisecond lookups) and counts this library's holdings found there;
  an inscription's `nabu show` names its findspot with the Pleiades id.

## Working the epigraphy desk

The generic desk surfaces — every desk answers to these, in working
order (enable once, sync, then query):

```
nabu enable epigraphy               # first time: put this desk's shelves in this box's profile
nabu sync epigraphy                 # fetch/refresh the desk's enabled members
nabu list --axis epigraphy          # the shelf census, this desk only
nabu axis epigraphy                 # the desk card: members, holdings, gold coverage
nabu search WORD --axis epigraphy   # a query scoped to this desk's shelves
```

This desk's own surfaces:

```
nabu place Segesta                    # the place card — Pleiades id, period band, coordinates, holdings found there
nabu search --fuzzy ']ανδρα μοι εν['  # damaged-line substring search, typed straight off the edition
nabu search manibus --type epitaph --province Britannia  # EDH genre facets composing with a text query (dis manibus on British epitaphs)
nabu search "στρατηγ*" --from 101 --to 300 --place oxyrhynch%  # the Oxyrhynchite strategoi by date and provenance
nabu search "στρατηγ*" --century 2 --axis epigraphy  # a query scoped to one century (negative = BCE, no year 0)
nabu search --century 2 --axis epigraphy  # term-less browse — every 2nd-c. inscription in corpus order, the century the content filter
nabu show urn:nabu:ogham:e-dev-001 --parallel  # an ogham stone beside its transliteration sibling
nabu search --lemma precor --axis epigraphy  # CEIPoM equivalence keys reach the Iguvine Tables' pesnimu
```


## Ask your model

With the [MCP server]({{ '/tools/#ask-your-model' | relative_url }}) connected, this desk answers conversational research questions. Each example ran live against this library:

- **“What survives from Segesta, across every corpus here?”** → `nabu_place Segesta` — The gazetteer card (Segesta/Egesta, Pleiades 462487 — settlement, archaic to late-antique, 37.94, 12.84) plus per-source holdings of documents carrying that upstream-asserted Pleiades id, and a labelled tail of findspot text-mentions not yet id-linked.
- **“Wage receipts from Oxyrhynchus?”** → `nabu_search μισθός (place: oxyrhynch%)` — Documentary papyri hits with provenance-filtered dating — the DDbDP at the artifact grain, lacunae preserved.

## The shelves

A source wears every desk it serves — these 75 answer this desk. Holdings are read live from the catalog and dated; a shelf with nothing synced yet says so.

| Source | Name | Holds | License | Holdings <span title="read live from the catalog">(as of 2 January 2027)</span> |
|---|---|---|---|---|
| `aio` | AIO — Attic Inscriptions Online (British School at Athens) | inscriptions | attribution | 4,002 docs / 67,429 passages |
| `armepic` | ArmEpiC — Armenian Epigraphic Corpus, ArtsakhEpiC (EPFL DHLAB) | inscriptions | nc | 50 docs / 374 passages |
| `ashli` | AshLI — Ashmolean Latin Inscriptions (Alison E. Cooley, University of Warwick) | texts | attribution | 931 docs / 2,042 passages |
| `calfa-inscriptions` | Corpus Inscriptionum Armenicarum Electronicum | texts | attribution | 7,348 docs / 21,304 passages |
| `ceipom` | CEIPoM — Corpus of the Epigraphy of the Italian Peninsula in the 1st Millennium BCE (Pitts, KU Leuven; Zenodo v1.3) | inscriptions | attribution | 3,871 docs / 5,303 passages |
| `ceipp-rongorongo` | CEIPP rongorongo corpus | texts | nc | 25 docs / 314 passages |
| `damos` | DĀMOS | texts | nc | 5,890 docs / 14,421 passages |
| `dharma-campa` | DHARMA Campā inscriptions | texts | attribution | 127 docs / 2,759 passages |
| `dharma-deccan` | DHARMA Task Force B | texts | attribution | 1,714 docs / 28,427 passages |
| `dharma-khmer` | DHARMA Corpus des inscriptions khmères | texts | attribution | 1,334 docs / 55,863 passages |
| `dharma-nusantara` | DHARMA Nusantara epigraphy | texts | attribution | 308 docs / 6,252 passages |
| `dharma-pyu` | DHARMA Corpus of Pyu Inscriptions | texts | attribution | 145 docs / 629 passages |
| `dharma-tamil` | DHARMA Tamil-country epigraphy | texts | attribution | 1,335 docs / 19,065 passages |
| `dio-epidoc` | DIO EpiDoc — Die Deutschen Inschriften, Epigraf volume dumps (DI 7, 77, 102) | inscriptions | attribution | 978 docs / 2,699 passages |
| `ecg` | Epigraphic Corpus of Georgia | texts | nc | 914 docs / 2,663 passages |
| `edb` | EDB — Epigraphic Database Bari (Christian inscriptions of Rome, EpiDoc data release) | texts | nc | 40,760 docs / 97,861 passages |
| `edcs` | EDCS — Epigraphik-Datenbank Clauss-Slaby (SDAM cleaned dump, Zenodo 7072337) | inscriptions | attribution | 513,781 docs / 513,781 passages |
| `edh` | EDH — Epigraphic Database Heidelberg | inscriptions | attribution | 81,881 docs / 406,306 passages |
| `edr` | EDR — Epigraphic Database Roma (EpiDoc data release) | inscriptions | attribution | 115,590 docs / 596,064 passages |
| `elephantine` | Elephantine — the Berlin ERC papyri and ostraca database | papyri & ostraca | attribution | 15,539 docs / 69,350 passages |
| `etrulab` | EtruLab Pilot Corpus | texts | attribution | 425 docs / 721 passages |
| `extrabiblical` | ETCBC extrabiblical | texts | nc | 13 docs / 1,800 passages |
| `ig-cyprus` | IG XV 1,1 | inscriptions | attribution | 982 docs / 1,680 passages |
| `iip` | Inscriptions of Israel/Palestine | inscriptions | nc | 5,499 docs / 17,823 passages |
| `iospe` | IOSPE³ — Ancient Inscriptions of the Northern Black Sea, third edition (King's College London and the Institute for the History of Material Culture, St Petersburg) | texts | attribution | 3,462 docs / 7,600 passages |
| `ircyr` | IRCyr2020 | texts | attribution | 5,342 docs / 15,209 passages |
| `irt` | IRT2021 | texts | attribution | 3,285 docs / 10,465 passages |
| `isicily` | I.Sicily — the inscriptions of ancient Sicily (Prag, Oxford / ERC Crossreads) | inscriptions | attribution | 6,784 docs / 18,056 passages |
| `itant` | Corpus ItAnt | inscriptions | nc | 1,160 docs / 1,283 passages |
| `kyprianos` | Kyprianos — the Würzburg database of ancient ritual texts and objects (Coptic magical papyri) | texts | attribution | 1,766 docs / 13,428 passages |
| `latinnow` | LatinNow — inscribed objects of the north-western Roman provinces (LatinNowProjectData) | texts | attribution | 37,106 docs / 37,106 passages |
| `lexlep` | Lexicon Leponticum | inscriptions | nc | 494 docs / 570 passages |
| `lexlep-characters` | Lexicon Leponticum | feature module | nc | Lepontic letters — names, sounds and alphabet order on the sign card |
| `lexlep-words` | Lexicon Leponticum | dictionary | nc | 831 entries |
| `linear-a-accounting` | An accounting edition of the Linear A administrative documents | texts | attribution | 1,418 docs / 2,376 passages |
| `memis` | MEMIS — Epigraphic corpus of Medieval and Early Modern inscriptions in Slovenia 1.0 (Pobežin, ZRC SAZU) | inscriptions | attribution | 51 docs / 473 passages |
| `meroitic-griffith` | Meroitic inscriptions in Griffith's editions | inscriptions | attribution | 396 docs / 467 passages |
| `nabu-places` | nabu-places — the place-matching decisions registry | feature module | attribution | place-decisions registry — which gazetteer place a source's name denotes |
| `neopunic-jongeling` | Neo-Punic inscriptions | texts | attribution | 593 docs / 1,741 passages |
| `nrich-geumseokmun` | 한국금석문 | texts | attribution | 12,479 docs / 248,490 passages |
| `obi-burmese` | OBI | texts | attribution | 1,121 docs / 25,238 passages |
| `ociana` | OCIANA — Online Corpus of the Inscriptions of Ancient North Arabia | inscriptions | research_private | 36,794 docs / 36,794 passages |
| `ogham` | OG(H)AM — Ogham in 3D v2.0 (DIAS / Maynooth) | inscriptions | nc | 873 docs / 1,053 passages |
| `open-etruscan` | OpenEtruscan — Etruscan Machine Learning Corpus (Zenodo 20075836) | inscriptions | attribution | 8,047 docs / 8,047 passages |
| `papygreek` | PapyGreek Treebanks | texts | attribution | 558 docs / 4,554 passages |
| `papyri-ddbdp` | Papyri.info | papyri | attribution | 72,466 docs / 1,131,256 passages |
| `papyri-wl` | Papyri-Wörterlisten | dictionary | attribution | 38,606 entries |
| `paramara` | Paramāra epigraphy | texts | attribution | 114 docs / 2,373 passages |
| `pathyris-topography` | Pathyris Topography Database | texts | attribution | 82 docs / 374 passages |
| `pgp-geniza` | Princeton Geniza Project | texts | nc | 9,848 docs / 303,860 passages |
| `pleiades` | Pleiades — ancient-world gazetteer (place resolver instrument) | feature module | attribution | ancient-world gazetteer behind nabu place and the findspot line |
| `riig` | RIIG — Recueil informatisé des inscriptions gauloises (Ausonius/ANR) | inscriptions | attribution | 495 docs / 1,357 passages / 1,599 entries |
| `rundata` | Rundata — Scandinavian Runic-text Database (SRDB, via rundata.info) | inscriptions | odbl | 30,647 docs / 30,645 passages |
| `rune-poems` | The Norwegian and Icelandic Rune Poems | texts | attribution | 2 docs / 32 passages |
| `runesdb` | RuneS-DB — runic inscriptions of the Göttingen Academy project RuneS (TEI) | texts | attribution | 983 docs / 1,981 passages |
| `siddham` | Siddham Epigraphic Archive | texts | attribution | 427 docs / 6,334 passages |
| `sigla` | SigLA — The Signs of Linear A: a paleographical database (Salgarella & Castellan) | inscriptions | nc | 787 docs / 3,097 passages |
| `sii-clean` | South Indian Inscriptions | texts | attribution | 18,857 docs / 318,813 passages |
| `telamon` | Telamon — the ancient Greek inscriptions of Bulgaria (IGBulg, ed. G. Mihailov; re-encoded by the Telamon project, Sofia University) | texts | nc | 293 docs / 1,030 passages |
| `tir` | Thesaurus Inscriptionum Raeticarum | inscriptions | nc | 389 docs / 434 passages |
| `tir-characters` | Thesaurus Inscriptionum Raeticarum | feature module | nc | Raetic letters — names, sounds and alphabet order on the sign card |
| `tir-words` | Thesaurus Inscriptionum Raeticarum | dictionary | nc | 165 entries |
| `tlhdig` | TLHdig — Thesaurus Linguarum Hethaeorum digitalis (Beta 0.4, Zenodo 24373727) | tablets | attribution | 25,287 docs / 433,762 passages |
| `trismegistos` | Trismegistos TexRelations | feature module | attribution | concordance resolving Trismegistos references across corpora |
| `trismegistos-geo` | Trismegistos Geo — places database (gazetteer instrument) | feature module | attribution | Trismegistos ancient-world gazetteer — the tm: place lane |
| `ucd` | UCD — Unicode Character Database core (universal character-identity instrument) | feature module | open | Unicode character identity — names, categories, numeric values |
| `usep` | USEP — the U.S. Epigraphy Project (Brown University Library) | texts | nc | 3,993 docs / 11,205 passages |
| `wiktionary-mul` | Wiktionary Translingual characters | dictionary | attribution | 46,936 entries |
| `wiktionary-obm` | Wiktionary Moabite | dictionary | attribution | 34 entries |
| `wiktionary-phn` | Wiktionary Phoenician | dictionary | attribution | 193 entries |
| `wiktionary-sem-amm` | Wiktionary Ammonite | dictionary | attribution | 10 entries |
| `wiktionary-xib` | Wiktionary Iberian | dictionary | attribution | 45 entries |
| `wiktionary-xls` | Wiktionary Lusitanian | dictionary | attribution | 7 entries |
| `wiktionary-xpg` | Wiktionary Phrygian | dictionary | attribution | 117 entries |
| `wiktionary-xpu` | Wiktionary Punic | dictionary | attribution | 119 entries |

**Languages on this desk** <span title="read live from the catalog">(live doc-or-entry counts as of 2 January 2027)</span>: `lat` 770,568 · `grc` 141,990 · `mul` 46,936 · `xna` 36,758 · `eng` 34,975 · `hit` 22,891 · `non` 20,442 · `tam-Latn` 10,753 · `xcl` 7,159 · `ett` 6,717 … and 123 more (`nabu axis epigraphy` lists all).

## Terminal setup

- **Ogham (pgl):** nabu spaces the letters with U+1680 (stemline-continuing)
  so they do not merge; install `font-noto-sans-ogham`.
- **Old Italic / Runic:** the inscription text is stored in Latin
  transliteration (the language tags name the alphabet); the native blocks
  surface only in headwords — install `font-noto-sans-old-italic` and
  `font-noto-sans-runic` for those.
- **Cuneiform / Hittite tablets:** stored in Latin transliteration, so no
  cuneiform font is needed.

The full guidance, per script, is on the [display page](https://github.com/arvicco/nabu/blob/main/docs/display.md).

---

One of the [32 research desks]({{ '/axis/' | relative_url }}); the flat shelf map is [The Library]({{ '/library/' | relative_url }}) and the reasoning is [docs/axes.md](https://github.com/arvicco/nabu/blob/main/docs/axes.md).
