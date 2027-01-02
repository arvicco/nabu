---
title: "Germanic — The Germanicist"
permalink: /axis/germanic/
description: >-
  The Germanicist's desk: its shelves, instruments, CLI recipes and terminal setup.
---

> The Germanicist — Gothic and Old English to the Norse sagas and the runestones, the word-hoard of all three branches.

All three branches, oldest layer to the print era. Gothic: the Wulfila Bible lemmatized, beside the proiel/ud treebanks. English: Old English verse and prose parsed (ASPR, YCOE, YCOEP, ISWOC) with Bosworth-Toller and Beowulf in Klaeber's edition (perseus-anglit); Middle English (CME, PCMEP, the MED headword list); early modern English at scale (EEBO-TCP, ECCO-TCP, Evans-TCP, PCEEC2's letters, EMMO's manuscripts, LEME's lexicons, the Stationers' Register, the Statutes of the Realm, British Library and Wellcome books). Continental West Germanic: Old High German and Old Saxon (ReA, the Heliand in HeliPaD), Middle High German (ReM), Early New High German (ReF, IPCHG), Middle Low German and Low Rhenish (ReN), the German print era (DTA, the Wolfenbüttel editions, the Deutsche Inschriften), Old Dutch, Early Middle Dutch and Old Frisian (the INT corpora), Dutch literature and newspapers (DBNL, Delpher), historical Yiddish (PPCHY). North Germanic: Old Icelandic sagas and manuscripts (IcePaHC, the Saga Corpus, Menota, the OICEN transcriptions) with Cleasby-Vigfusson and Zoëga, Faroese (FarPaHC), Old Norwegian and the Poetic Edda (Menotec), Old and early modern Swedish (Fornsvenska, Söderwall and Schlyter, Språkbanken's early modern Swedish corpora, the SDHK charters), Danish and Norwegian literature (ADL, Kierkegaard, Ibsen, MeMo, the Norwegian National Library), and the runic inscriptions (Rundata, RuneS, dual-tagged epigraphy). The Wiktionary historical-language shelves (Gothic, Old Norse, Old Swedish, Old Frisian, Middle Dutch, Middle English, Middle High German, Scots) round it out.

The desk spans all three Germanic branches. **East** is Gothic (Wulfila,
gold-lemmatized in PROIEL). **West** runs Old English (ASPR verse, ISWOC
prose), the Old Saxon *Heliand* (HeliPaD), and Middle High German (the ReM
manuscripts). **North** arrives in force: Old Icelandic through IcePaHC — a
rule-based UD conversion of the Icelandic Parsed Historical Corpus, filed
under `is` — Old Norwegian and the Poetic Edda of Codex Regius through
Menotec (`non`), and, dual-tagged with the epigraphy desk, the runic
inscriptions of Rundata. The wave went live 2026-07-22 with the
owner-verified first syncs — all five shelves hold their corpora below.
Newest on the desk: ReN, the Middle Low German / Low Rhenish reference
corpus (1200–1650, `gml` — the Hanseatic rung between ReM and the Norse
shelves): 235 texts, 1.49 M gold-annotated tokens, live below.

**Main holdings**: ASPR (`aspr`) · DOEC (`doec`) · ReA (`rea`) · Menota (`menota`) · MHDBDB (`mhdbdb`) · Corpus of Middle English Prose and Verse (`cme`) · Deutsches Textarchiv (`dta`). The full table of sources is [below](#the-shelves).

New here? The [Quickstart]({{ '/quickstart/' | relative_url }}) sets up the library in minutes.

## Examples

{% include desk_examples/germanic.md %}

## The desk's instruments

- **Gold-lemma languages:** got (Gothic, on the PROIEL and UD treebanks),
  ang (Old English — ASPR verse and ISWOC prose, the West-Saxon Mark), and
  — live since the 2026-07-22 wave — gmh (ReM's 2.10M rows, instantly the
  corpus's third-largest gold pool), non (Menotec's PROIEL-scheme Old
  Norwegian and the Edda, 258K) and osx (HeliPaD's gold form-lemma
  Heliand) and is (IcePaHC via the ud sync — 812K rows, straight in at
  #4 of all the gold pools: the deepest North Germanic lemma lane).
- **Dictionary:** Bosworth-Toller (`nabu define aethele --lang ang` folds
  æ/þ/ð to find æþele).
- **Alignment work:** `nt` — Gothic (Wulfila) and Old English (the ISWOC
  West-Saxon Gospel of Mark). The Gothic × OCS `cognates` join is strongest
  from this desk.
- **The runic five-lane design (Rundata):** each inscription is one
  document keyed on its signum (`urn:nabu:rundata:u-344`); the bare urn is
  the scholarly Latin transliteration (the notation legend is content, never
  stripped), and up to four sibling lanes — `-fvn`/`-rsv` normalisations,
  `-eng`/`-swe` translations — ride beside it, reached with `show
  --parallel`.
- **The timeline desk:** Rundata is the germanic desk's first dated lane —
  the RundataDates extractor puts each inscription's SRDB year envelope and
  find-spot on the calendar, so `--from/--to`, `--century` and `--place`
  scope the runestones. (gmq-pro tags the urnordisk-dated inscriptions —
  Proto-Norse, for which no ISO code exists.)

## Working the germanic desk

The generic desk surfaces — every desk answers to these, in working
order (enable once, sync, then query):

```
nabu enable germanic               # first time: put this desk's shelves in this box's profile
nabu sync germanic                 # fetch/refresh the desk's enabled members
nabu list --axis germanic          # the shelf census, this desk only
nabu axis germanic                 # the desk card: members, holdings, gold coverage
nabu search WORD --axis germanic   # a query scoped to this desk's shelves
```

This desk's own surfaces:

```
nabu show urn:nabu:aspr:A4.1:1        # Beowulf, line 1
nabu show urn:nabu:rundata:u-344 --parallel  # the Yttergärde runestone beside its normalisation and translation lanes
nabu show urn:nabu:menotec:non-edda-regius-dep  # the Poetic Edda, Codex Regius (Menotec)
nabu search --word cyning --lang ang  # whole-word match on an Old English form (ASPR/ISWOC)
nabu search liudi --lang osx --axis germanic  # the Old Saxon Heliand text (HeliPaD)
nabu search --lemma konungr --lang non --axis germanic  # the Menotec gold lemma lane — kings across the Edda and the sagas
nabu define aethele --lang ang        # Bosworth-Toller, with the æ/þ/ð fold
nabu formulas urn:nabu:aspr:A4.1      # the Old English poetic formulas of Beowulf
```


## Ask your model

With the [MCP server]({{ '/tools/#ask-your-model' | relative_url }}) connected, this desk answers conversational research questions. Each example ran live against this library:

- **“Where does Gothic guþ come from, and who are its cousins?”** → `nabu_etym guþ (lang: got)` — Proto-Germanic *gudą with 64 cognates (nine attested in this library, counts shown: Gothic 𐌲𐌿𐌸 ×914, Old Norse guð ×1,337, Middle High German got ×6,995 …) and the PIE ancestors *ǵʰutós "libated" / *gʷʰew- "to venerate" above it.

## The shelves

A source wears every desk it serves — these 88 answer this desk. Holdings are read live from the catalog and dated; a shelf with nothing synced yet says so.

| Source | Name | Holds | License | Holdings <span title="read live from the catalog">(as of 2 January 2027)</span> |
|---|---|---|---|---|
| `adl` | Arkiv for Dansk Litteratur | texts | open | 161 docs / 520,701 passages |
| `antwerp-deeds` | The Little Hands of Antwerp | texts | attribution | 469 docs / 470 passages |
| `aspr` | ASPR — The Anglo-Saxon Poetic Records (Krapp & Dobbie; OTA 3009) | texts | attribution | 349 docs / 30,550 passages |
| `blbooks` | British Library Digitised Books c.1510–c.1900 | texts · [print tier]({{ '/library/' | relative_url }}#the-two-tiers) | open | 2,497 docs / 230,206 passages |
| `bokselskap` | Bokselskap — digital editions of Norwegian literature (Det norske språk- og litteraturselskap) | texts | research_private | 460 docs / 659,851 passages |
| `bosworth-toller` | Bosworth-Toller — An Anglo-Saxon Dictionary (LINDAT dump) | dictionary | attribution | 62,815 entries |
| `clark-hall` | Clark Hall — A Concise Anglo-Saxon Dictionary (2nd ed., 1916), Project Gutenberg | dictionary | open | 36,700 entries |
| `cleasby-vigfusson` | Cleasby-Vigfusson, An Icelandic-English Dictionary | dictionary | attribution | 35,207 entries |
| `cme` | Corpus of Middle English Prose and Verse | texts | open | 297 docs / 1,355,279 passages |
| `corpus-gysseling` | Corpus Gysseling — 13th-c. Early Middle Dutch, lemma+POS (INT/IvdNT) | texts | research_private | 2,226 docs / 207,793 passages |
| `corpus-oudfries` | Corpus Oudfries — Old Frisian text witnesses c. 1200–1550, lemma+POS (INT/IvdNT) | texts | research_private | 177 docs / 14,136 passages |
| `corpus-oudnederlands` | Corpus Oudnederlands — Old Dutch word material 475–1200 (INT/IvdNT) | texts | research_private | 89 docs / 5,745 passages |
| `crm14` | CRM14 — Corpus Van Reenen–Mulder: 14th-century Middle Dutch charters, lemma + word class | texts | research_private | 3,856 docs / 28,011 passages |
| `dbnl` | DBNL — Digitale Bibliotheek voor de Nederlandse Letteren, public-domain collection (KB) | texts | attribution | 3,653 docs / 950,870 passages |
| `delpher-newspapers` | Delpher open newspaper archive 1618–1879 | texts · [print tier]({{ '/library/' | relative_url }}#the-two-tiers) | attribution | 8,559 docs / 68,690 passages |
| `dio-epidoc` | DIO EpiDoc — Die Deutschen Inschriften, Epigraf volume dumps (DI 7, 77, 102) | inscriptions | attribution | 978 docs / 2,699 passages |
| `diplomatarium-norvegicum` | Diplomatarium Norvegicum — the medieval Norwegian charters and letters, volumes I–XXIII | texts | attribution | 18,982 docs / 31,768 passages |
| `doec` | DOEC — Dictionary of Old English Corpus in Electronic Form (2000) | texts | research_private | 3,037 docs / 202,251 passages |
| `dta` | Deutsches Textarchiv | texts | attribution | 5,478 docs / 729,090 passages |
| `ecco-tcp` | ECCO-TCP — Eighteenth Century Collections Online, Text Creation Partnership | texts · [print tier]({{ '/library/' | relative_url }}#the-two-tiers) | open | 3,101 docs / 2,698,257 passages |
| `eebo-tcp` | EEBO-TCP — Early English Books Online, Text Creation Partnership (Phases I–II) | texts · [print tier]({{ '/library/' | relative_url }}#the-two-tiers) | open | 60,325 docs / 25,073,338 passages |
| `emmo` | EMMO — Early Modern Manuscripts Online (Folger Shakespeare Library) | texts | attribution | 100 docs / 196 passages |
| `evans-tcp` | Evans-TCP — Early American Imprints, Text Creation Partnership | texts · [print tier]({{ '/library/' | relative_url }}#the-two-tiers) | open | 5,012 docs / 1,724,184 passages |
| `farpahc` | FarPaHC — Faroese Parsed Historical Corpus 0.1 | texts | attribution | 3 docs / 3,713 passages |
| `fornsvenska` | Fornsvenska textbanken | texts | attribution | 155 docs / 170,872 passages |
| `fritzner` | Fritzner, Ordbog over det gamle norske Sprog | dictionary | attribution | 42,021 entries |
| `fsv-lexica` | Språkbanken Old Swedish dictionaries | dictionary | attribution | 51,811 entries |
| `grand-tour` | Grand Tour digital | texts | attribution | 4 docs / 515 passages |
| `hab-edoc` | Herzog August Bibliothek Wolfenbüttel | texts · [print tier]({{ '/library/' | relative_url }}#the-two-tiers) | attribution | 1,050 docs / 37,229 passages |
| `helipad` | HeliPaD — the Heliand Parsed Database (Walkden; Zenodo 4395040, v0.9) | treebank | attribution | 1 docs / 3,549 passages |
| `helsinki` | Helsinki Corpus of English Texts | texts | research_private | 432 docs / 24,065 passages |
| `ibsen-skrifter` | Henrik Ibsens skrifter | texts | nc | 2,728 docs / 97,098 passages |
| `icepahc` | IcePaHC — Icelandic Parsed Historical Corpus (release 2024.03) | treebank | attribution | 61 docs / 73,029 passages |
| `ipchg` | IPCHG — Indiana Parsed Corpus of Historical (High) German | treebank | attribution | 145 docs / 59,229 passages |
| `iswoc` | ISWOC Treebank | texts | nc | 5 docs / 2,536 passages |
| `kalkar` | Kalkar, Ordbog til det ældre danske Sprog | dictionary | attribution | 45,204 entries |
| `koenigsfelden` | Königsfelden | texts | attribution | 1,099 docs / 59,414 passages |
| `leme` | LEME — Lexicons of Early Modern English (University of Toronto), the LEME-XML texts on TSpace | dictionary | attribution | 943,211 entries |
| `lnb-newspapers` | Baltic German newspapers of Riga and Libau, 1802–1939 | texts | attribution | 56,999 docs / 1,196,901 passages |
| `luebben-walther` | Lübben & Walther | dictionary | open | 31,398 entries |
| `mayhew-skeat` | Mayhew & Skeat — A Concise Dictionary of Middle English (1888), Project Gutenberg | dictionary | open | 11,249 entries |
| `med-headwords` | Middle English Dictionary | dictionary | nc | 57,094 entries |
| `memo` | MeMo corpus v1.1 | texts | open | 858 docs / 269,728 passages |
| `menota` | Menota — the Medieval Nordic Text Archive (clarino.uib.no) | texts | attribution | 91 docs / 229,501 passages |
| `menotec` | Menotec — Old Norwegian treebanks + the Poetic Edda (Codex Regius), PROIEL scheme | texts | nc | 7 docs / 20,308 passages |
| `mhdbdb` | MHDBDB — Mittelhochdeutsche Begriffsdatenbank (Salzburg), TEI-XML repository v1.1.0 | texts | nc | 658 docs / 1,500,502 passages |
| `middle-dutch-witnesses` | Witnessing Middle Dutch Textual Traditions | texts | attribution | 48 docs / 28,643 passages |
| `nb-no` | Nasjonalbiblioteket | texts · [print tier]({{ '/library/' | relative_url }}#the-two-tiers) | open | 9 docs / 3,940 passages |
| `nysvenska` | Early Modern Swedish | texts · [print tier]({{ '/library/' | relative_url }}#the-two-tiers) | attribution | 59 docs / 222,049 passages |
| `oedt` | Old English Dependency Treebank | texts | attribution | 9 docs / 2,813 passages |
| `oic-htr` | OICEN corpus | texts | attribution | 373 docs / 25,792 passages |
| `pceec2` | PCEEC2 — Parsed Corpus of Early English Correspondence, second edition | treebank | nc | 4,969 docs / 105,382 passages |
| `pcmep` | PCMEP — Parsed Corpus of Middle English Poetry (Zimmermann) | treebank | research_private | 57 docs / 21,693 passages |
| `perseus-anglit` | Perseus Digital Library | texts | attribution | 2 docs / 86 passages |
| `ppchy` | PPCHY — Penn Parsed Corpus of Historical Yiddish (Santorini) | treebank | nc | 63 docs / 17,861 passages |
| `proiel` | PROIEL Treebank | treebank | nc | 12 docs / 51,621 passages |
| `rea` | ReA — Referenzkorpus Altdeutsch 1.2 (Old High German and Old Saxon, Deutsch Diachron Digital) | texts | nc | 127 docs / 43,489 passages |
| `ref` | ReF — Referenzkorpus Frühneuhochdeutsch (1350–1650), v1.0.2 | texts | attribution | 190 docs / 447,115 passages |
| `rem` | ReM — Referenzkorpus Mittelhochdeutsch (1050–1350), v2.1 | texts | attribution | 406 docs / 355,449 passages |
| `ren` | ReN — Referenzkorpus Mittelniederdeutsch/Niederrheinisch (1200–1650), v1.1 | texts | attribution | 235 docs / 297,504 passages |
| `rundata` | Rundata — Scandinavian Runic-text Database (SRDB, via rundata.info) | inscriptions | odbl | 30,647 docs / 30,645 passages |
| `rune-poems` | The Norwegian and Icelandic Rune Poems | texts | attribution | 2 docs / 32 passages |
| `runesdb` | RuneS-DB — runic inscriptions of the Göttingen Academy project RuneS (TEI) | texts | attribution | 983 docs / 1,981 passages |
| `saga-corpus` | The Saga Corpus | texts | attribution | 49 docs / 101,308 passages |
| `sdhk` | SDHK medieval charters | texts | attribution | 12,169 docs / 150,522 passages |
| `sks` | Søren Kierkegaards Skrifter | texts | open | 211 docs / 44,242 passages |
| `stationers-register` | Stationers' Register Online | texts | attribution | 10,453 docs / 26,047 passages |
| `statutes-realm` | Statutes of the Realm, vols 5–7 | texts | open | 661 docs / 8,797 passages |
| `transcriboquest-2025` | TranscriboQuest 2025 — medieval vernacular religious manuscripts, 11th–15th c. | texts | attribution | 7 docs / 1,272 passages |
| `ud` | Universal Dependencies treebanks | treebank | nc | 143 docs / 430,465 passages |
| `wellcome` | Wellcome Collection | texts · [print tier]({{ '/library/' | relative_url }}#the-two-tiers) | open | 26,014 docs / 5,939,759 passages |
| `wiktionary-ang` | Wiktionary Old English | dictionary | attribution | 68,904 entries |
| `wiktionary-dum` | Wiktionary Middle Dutch | dictionary | attribution | 2,342 entries |
| `wiktionary-enm` | Wiktionary Middle English | dictionary | attribution | 56,687 entries |
| `wiktionary-gmh` | Wiktionary Middle High German | dictionary | attribution | 2,142 entries |
| `wiktionary-gmq-osw` | Wiktionary Old Swedish | dictionary | attribution | 1,440 entries |
| `wiktionary-gmq-pro` | Wiktionary Proto-Norse | dictionary | attribution | 397 entries |
| `wiktionary-goh` | Wiktionary Old High German | dictionary | attribution | 3,744 entries |
| `wiktionary-got` | Wiktionary Gothic | dictionary | attribution | 23,034 entries |
| `wiktionary-non` | Wiktionary Old Norse | dictionary | attribution | 11,403 entries |
| `wiktionary-odt` | Wiktionary Old Dutch | dictionary | attribution | 1,876 entries |
| `wiktionary-ofs` | Wiktionary Old Frisian | dictionary | attribution | 654 entries |
| `wiktionary-osx` | Wiktionary Old Saxon | dictionary | attribution | 2,337 entries |
| `wiktionary-sco` | Wiktionary Scots | dictionary | attribution | 6,042 entries |
| `wulfila` | Project Wulfila | texts | nc | 21 docs / 4,340 passages |
| `ycoe` | YCOE — York-Toronto-Helsinki Parsed Corpus of Old English Prose | texts | research_private | 100 docs / 109,657 passages |
| `ycoep` | YCOEP — York-Helsinki Parsed Corpus of Old English Poetry | texts | research_private | 14 docs / 6,333 passages |
| `zoega` | Zoëga, A Concise Dictionary of Old Icelandic | dictionary | attribution | 29,951 entries |

Private research materials are not listed.

**Languages on this desk** <span title="read live from the catalog">(live doc-or-entry counts as of 2 January 2027)</span>: `en` 605,344 · `ang` 180,057 · `ita` 168,454 · `lat` 159,818 · `non` 139,411 · `enm` 130,081 · `de` 65,844 · `fra` 65,816 · `sv` 57,060 · `da` 50,407 … and 59 more (`nabu axis germanic` lists all).

**Carried in by multilingual packs** (`ud` — whole-source members whose other languages ride along, as of 2 January 2027): `orv` 9 · `fi` 8 · `et` 6 · `pro` 6 · `oge` 5 … and 33 more (`nabu axis germanic` lists all).

## Terminal setup

- **Gothic (got):** nabu does nothing; install `font-noto-sans-gothic`.
- **Old English (ang):** Latin script with æ/þ/ð — any extended-Latin font
  (Noto Sans Mono covers it); no install needed.
- **Old Icelandic / Old Norwegian (is/non):** IcePaHC and Menotec store the
  text in Latin script (þ/ð/æ/ǫ) — the terminal default suffices, no install.
- **Old Saxon (osx):** the HeliPaD Heliand is Latin-script Penn bracketing
  (uu for w); nothing to install.
- **Middle High German (gmh):** ReM's diplomatic transcription keeps the
  long ſ (U+017F) and combining editorial marks — any Unicode font renders
  them (Noto Sans Mono); nabu's search fold maps ſ→s, so you need not type it.
- **Runic (Rundata):** the transliteration IS the text — a scholarly Latin
  transliteration with zero runic codepoints stored, so no runic font is
  needed; the notation legend (`§A`/`§B` sides, `|` boundaries, a leading `"`
  marking a name) is content and never stripped, and the normalisation and
  translation lanes are sibling documents reached with `show --parallel`
  (docs/display.md §4).

The full guidance, per script, is on the [display page](https://github.com/arvicco/nabu/blob/main/docs/display.md).

---

One of the [32 research desks]({{ '/axis/' | relative_url }}); the flat shelf map is [The Library]({{ '/library/' | relative_url }}) and the reasoning is [docs/axes.md](https://github.com/arvicco/nabu/blob/main/docs/axes.md).
