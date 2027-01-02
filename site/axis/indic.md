---
title: "Indic — The Indologist"
permalink: /axis/indic/
description: >-
  The Indologist's desk: its shelves, instruments, CLI recipes and terminal setup.
---

> The Indologist — Veda to sastra, the Sanskrit library and its instruments.

The Sanskrit, Prakrit and Pali lane: GRETIL and SARIT, the DCS treebank, Monier-Williams, the Vedic UD treebank, and SuttaCentral's canon.

**Main holdings** <span title="read live from the catalog">(largest first, as of 2 January 2027)</span>: MITRA-parallel (`mitra-parallel`) · Project Madurai (`madurai`) · Digital Corpus of Sanskrit (`dcs`) · GRETIL (`gretil`) · SuttaCentral (`suttacentral`). The full table of sources is [below](#the-shelves).

New here? The [Quickstart]({{ '/quickstart/' | relative_url }}) sets up the library in minutes.

## Examples

{% include desk_examples/indic.md %}

## The desk's instruments

- **The Sanskrit, Prakrit and Pali lane:** GRETIL (780 editions — epic,
  purāṇa, kāvya, śāstra, the Ṛgveda with Vedic accents), SARIT, the DCS
  treebank (IAST), the Vedic UD treebank, and SuttaCentral's canon.
- **Dictionary:** Monier-Williams (`mw`) — 193,890 entries, SLP1
  transcoded to IAST; its citations resolve into GRETIL at verse grain and
  its Greek/Latin/Gothic cognate notes feed `nabu etym`.

## Working the indic desk

The generic desk surfaces — every desk answers to these, in working
order (enable once, sync, then query):

```
nabu enable indic               # first time: put this desk's shelves in this box's profile
nabu sync indic                 # fetch/refresh the desk's enabled members
nabu list --axis indic          # the shelf census, this desk only
nabu axis indic                 # the desk card: members, holdings, gold coverage
nabu search WORD --axis indic   # a query scoped to this desk's shelves
```

This desk's own surfaces:

```
nabu define amsa                      # Monier-Williams, with GRETIL-resolved citations
nabu search धर्मन् --lang san         # the cross-script fold — Devanagari finds the IAST dharman
nabu show urn:nabu:gretil:sa_rAmAyaNa --display translit  # the Rāmāyaṇa in IAST (Devanagari shelves render to IAST; IAST passes through)
nabu search --lemma deva --lang san --morph case=loc --axis indic  # DCS gold morphology — deva, locative attestations only
nabu vocab urn:nabu:dcs:143:1067      # distinctive vocabulary of a Rāmāyaṇa book (DCS gold lemmas)
```


## Ask your model

With the [MCP server]({{ '/tools/#ask-your-model' | relative_url }}) connected, this desk answers conversational research questions. Each example ran live against this library:

- **“dharma across the Sanskrit corpus, by lemma.”** → `nabu_search (lemma: dharma, lang: san)` — DCS hits with inflected surface forms (dharmeṇa, dharmaś) and the lexicon gloss beside each — upaniṣads first, ranked by relevance.

## The shelves

A source wears every desk it serves — these 68 answer this desk. Holdings are read live from the catalog and dated; a shelf with nothing synced yet says so.

| Source | Name | Holds | License | Holdings <span title="read live from the catalog">(as of 2 January 2027)</span> |
|---|---|---|---|---|
| `ambuda` | Ambuda — the online Sanskrit library (TEI export) | texts | attribution | 342 docs / 111,972 passages |
| `ap90` | Apte | dictionary | nc | 34,882 entries |
| `bhsd` | Edgerton | dictionary | nc | 17,839 entries |
| `dacon` | DACON — Diachronic Annotated Corpus of Newar (O'Neill & Meelen) | texts | attribution | 4 docs / 977 passages |
| `dcs` | Digital Corpus of Sanskrit | treebank | attribution | 15,943 docs / 770,401 passages / 300,763 entries |
| `dharma-deccan` | DHARMA Task Force B | texts | attribution | 1,714 docs / 28,427 passages |
| `dharma-mdt` | DHARMA text metadata | texts | attribution | 734 docs |
| `dharma-tamil` | DHARMA Tamil-country epigraphy | texts | attribution | 1,335 docs / 19,065 passages |
| `dpd` | Digital Pāḷi Dictionary | dictionary | nc | 89,860 entries |
| `dsbc` | Digital Sanskrit Buddhist Canon | texts | nc | 427 docs / 162,308 passages |
| `gra` | Grassmann | dictionary | nc | 12,783 entries |
| `gretil` | GRETIL — Göttingen Register of Electronic Texts in Indian Languages (TEI corpus) | texts | nc | 784 docs / 750,343 passages |
| `gretil-legacy` | GRETIL legacy e-texts | texts | nc | 22 docs / 83,383 passages |
| `gretil-lemmas` | GRETIL lemmatized | feature module | nc | lemma layer — automatic lemmas on the GRETIL Sanskrit texts |
| `gu-wikisource` | Gujarati Wikisource | texts | attribution | 207 docs / 1,462 passages |
| `gundert` | Gundert, A Malayalam and English Dictionary | dictionary | attribution | 9,291 entries |
| `kannada-texts` | Kannada Digital Texts Project | texts | attribution | 20 docs / 19,616 passages |
| `madras-lexicon` | Tamil Lexicon of the University of Madras | dictionary | nc | 107,450 entries |
| `madurai` | Project Madurai | texts | attribution | 755 docs / 1,214,683 passages |
| `mahan-kosh` | Mahan Kosh (Bhai Kahan Singh Nabha, 1930) — the Gurmukhi text, Sikhi.io JSON packaging | dictionary | attribution | 64,218 entries |
| `mitra-parallel` | MITRA-parallel — Sanskrit–Tibetan–Chinese aligned Buddhist corpus (Dharmamitra, v3) | texts | nc | 16,172 docs / 3,381,310 passages |
| `molesworth` | Molesworth, A Dictionary, Marathi and English | dictionary | nc | 63,788 entries |
| `mw` | Monier-Williams | dictionary | nc | 193,890 entries |
| `nabu-data` | nabu-data — Nabu's own published datasets, consumed back (form→lemma instrument) | feature module | attribution | the library's own published datasets, read back (form-to-lemma tables) |
| `newar-wikisource` | Multilingual Wikisource | texts | attribution | 37 docs / 1,632 passages |
| `or-wikisource` | Odia Wikisource | texts | attribution | 207 docs / 79,345 passages |
| `osbct` | Sixth Buddhist Council Tipiṭaka | texts | nc | 118 docs / 89,512 passages |
| `paia-sadda-mahannavo` | Sheth, Pāia-sadda-mahaṇṇavo, a Prakrit–Hindi dictionary | dictionary | attribution | 41,638 entries |
| `pali-canon-lemmas` | Pāli canon lemmatized | feature module | nc | lemma layer — DPD lemmas and gold judgments on the SuttaCentral Pāli canon |
| `paramara` | Paramāra epigraphy | texts | attribution | 114 docs / 2,373 passages |
| `platts` | Platts, A Dictionary of Urdū, Classical Hindī, and English | dictionary | nc | 56,282 entries |
| `polyglotta-tlb` | Thesaurus Literaturae Buddhicae | texts | attribution | 238 docs / 134,739 passages |
| `pracalit-htr-gt` | Pracalit HTR ground truth | texts | attribution | 1 docs / 213 passages |
| `prakrit-lexicons` | Prakrit Lexicons (A. Ollett) — Bollée's Bṛhatkalpabhāṣya glossary and Trivikrama's dēśya words | dictionary | attribution | 5,932 entries |
| `prakrit-texts` | Prakrit Digital Texts Project | texts | attribution | 31 docs / 36,391 passages |
| `pramana-jaina` | Pramāṇa | texts | research_private | 38 docs / 9,428 passages |
| `pts-ped` | PTS Pāli-English Dictionary | dictionary | nc | 15,654 entries |
| `pw` | Böhtlingk | dictionary | nc | 170,556 entries |
| `pwg` | Böhtlingk–Roth | dictionary | nc | 123,366 entries |
| `sarit` | SARIT — Search and Retrieval of Indic Texts (scholarly TEI editions) | texts | attribution | 83 docs / 346,313 passages |
| `shabados` | Shabad OS — Gurbāṇī and Panthic texts (Gurmukhī primary text) | texts | open | 127 docs / 141,264 passages |
| `siddham` | Siddham Epigraphic Archive | texts | attribution | 427 docs / 6,334 passages |
| `sii-clean` | South Indian Inscriptions | texts | attribution | 18,857 docs / 318,813 passages |
| `skd` | Rādhākāntadeva | dictionary | nc | 42,531 entries |
| `suttacentral` | SuttaCentral — bilara-data segmented canon (Pali Tipiṭaka + Chinese Āgamas + aligned English) | texts | open | 12,410 docs / 700,072 passages |
| `tamilex` | TAMILEX — critical editions of the classical Tamil corpus (Universität Hamburg) | texts | nc | 7,984 docs / 15,828 passages |
| `tamilex-lexicon` | TAMILEX lexicon — the dictionary in progress of the classical Tamil corpus | dictionary | attribution | 3,250 entries |
| `te-wikisource` | Telugu Wikisource | texts | attribution | 453 docs / 208,794 passages |
| `tipitaka-lk` | tipitaka.lk — Buddha Jayanthi Tripiṭaka and aṭṭhakathā, Pāli and Sinhala (Path Nirvana) | texts | research_private | 563 docs / 456,965 passages |
| `ud` | Universal Dependencies treebanks | treebank | nc | 143 docs / 430,465 passages |
| `vcp` | Tārānātha Tarkavācaspati | dictionary | nc | 50,135 entries |
| `vedaweb` | VedaWeb — the Rigveda with the University of Zurich morphological annotation (Cologne Center for eHumanities) | texts | attribution | 1,028 docs / 10,552 passages |
| `vedic-prose-corpus` | Vedic Prose Corpus — Hellwig, Sellmer and Amano, with automatic lemmas | texts | nc | 115 docs / 411,325 passages |
| `wiktionary-dra-pro` | Wiktionary Proto-Dravidian | dictionary | attribution | 389 entries |
| `wiktionary-dra-sdo-pro` | Wiktionary Proto-South Dravidian I | dictionary | attribution | 100 entries |
| `wiktionary-dv` | Wiktionary Dhivehi | dictionary | attribution | 2,047 entries |
| `wiktionary-inc-pro` | Wiktionary Proto-Indo-Aryan | dictionary | attribution | 5 entries |
| `wiktionary-kn` | Wiktionary Kannada | dictionary | attribution | 2,741 entries |
| `wiktionary-ml` | Wiktionary Malayalam | dictionary | attribution | 11,505 entries |
| `wiktionary-new` | Wiktionary Newar | dictionary | attribution | 434 entries |
| `wiktionary-oty` | Wiktionary Old Tamil | dictionary | attribution | 140 entries |
| `wiktionary-pa` | Wiktionary Punjabi | dictionary | attribution | 10,749 entries |
| `wiktionary-pi` | Wiktionary Pali | dictionary | attribution | 10,706 entries |
| `wiktionary-pra` | Wiktionary Prakrit | dictionary | attribution | 2,712 entries |
| `wiktionary-sa` | Wiktionary Sanskrit | dictionary | attribution | 15,065 entries |
| `wiktionary-si` | Wiktionary Sinhala | dictionary | attribution | 1,281 entries |
| `wiktionary-ta` | Wiktionary Tamil | dictionary | attribution | 13,855 entries |
| `wiktionary-te` | Wiktionary Telugu | dictionary | attribution | 23,325 entries |

**Languages on this desk** <span title="read live from the catalog">(live doc-or-entry counts as of 2 January 2027)</span>: `san` 982,846 · `pli` 123,912 · `ta` 107,450 · `pan` 75,061 · `mar` 63,788 · `urd` 56,282 · `pra` 50,305 · `tel` 23,875 · `tam-Latn` 21,987 · `mal` 20,796 … and 45 more (`nabu axis indic` lists all).

**Carried in by multilingual packs** (`ud` — whole-source members whose other languages ride along, as of 2 January 2027): `lat` 14 · `grc` 9 · `orv` 9 · `fi` 8 · `et` 6 … and 39 more (`nabu axis indic` lists all).

## Terminal setup

- **Devanagari (san):** nabu strips Vedic accents when present (IAST is left
  untouched); `--display translit` renders to IAST via `Nabu::Deva`. A
  conjunct-capable Devanagari fallback is needed — the macOS system default
  suffices. IAST diacritics (ā, ṁ, ṭ) render uniformly under **Noto Sans
  Mono** in the non-ASCII slot.

The full guidance, per script, is on the [display page](https://github.com/arvicco/nabu/blob/main/docs/display.md).

---

One of the [32 research desks]({{ '/axis/' | relative_url }}); the flat shelf map is [The Library]({{ '/library/' | relative_url }}) and the reasoning is [docs/axes.md](https://github.com/arvicco/nabu/blob/main/docs/axes.md).
