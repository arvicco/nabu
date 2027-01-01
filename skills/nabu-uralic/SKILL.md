---
name: nabu-uralic
description: "Methodological guidance for the uralic desk of a Nabu library (Uralicist): what its sources hold, their license classes, and the cautions to observe when searching, reading and citing them through the nabu MCP tools."
license: MIT
compatibility: "Requires the nabu MCP server (`bin/nabu mcp`, read-only, stdio) over a locally built Nabu catalog; tool names are the nabu_* set (nabu_status, nabu_search, nabu_show, and the desk instruments)."
metadata:
  desk: uralic
  origin: generated
  sources: "agricola digar-corpora erab erzya-nt-1821 giellalt-corpus giellalt-dicts hgds inel-enets inel-kamas inel-nenets inel-nganasan inel-selkup liv4ever mordvin-folk-poetry nytud-uralic omagyar paasonen-mw skvr tartu-livonian ud uralex vakk vks vnsk westoldturkic wiktionary-chm-pro wiktionary-et wiktionary-hu wiktionary-izh wiktionary-kca-pro wiktionary-koi wiktionary-kpv wiktionary-krl wiktionary-lud wiktionary-mdf wiktionary-mhr wiktionary-mns-cen wiktionary-mns-nor wiktionary-mns-pro wiktionary-mrj wiktionary-myv wiktionary-nio wiktionary-olo wiktionary-se wiktionary-sel-pro wiktionary-sjd wiktionary-sje wiktionary-sju wiktionary-sma wiktionary-smi-pro wiktionary-smj wiktionary-smn wiktionary-sms wiktionary-udm wiktionary-urj-fin-pro wiktionary-urj-mdv-pro wiktionary-urj-pro wiktionary-vep wiktionary-vot wiktionary-vro wiktionary-yrk-tun"
---

# The Uralicist — the `uralic` desk

The Uralicist — the Old Hungarian codices and Agricola's Finnish to the Samoyed field notebooks, one family across nine branches.

The Uralic family whole, Finnic and Saami to Hungarian, Mordvin, Permic, Ob-Ugric and Samoyedic. It opens on the held Finnic shelves (VKS's Old Literary Finnish of 1543–1810, VAKK's Old Written Estonian, the Estonian books of DIGAR in uncorrected OCR, the Estonian Wiktionary) and the comparative layer (UraLex's basic-vocabulary cognate sets; the Proto-Uralic, Proto-Finnic and Proto-Saami Wiktionary shelves; the West Old Turkic loans into Hungarian). The Old Hungarian codices, the Finnic folk poetry, the small Finnic languages, the Saami, Mordvin, Permic, Mari, Ob-Ugric and Samoyedic corpora and the Uralic treebanks join as their packets land. Where a language has little written history, modern fieldwork documentation is in scope, its recording period stated.

## Sources on this desk

The class is the machine-actionable reading of each source's data license; the
verbatim upstream terms are in `docs/02-sources.md` of the Nabu repository.

<!-- nabu:skill-sources:begin — generated from config/sources/ by `rake skills:scaffold`; edit outside this block -->
| Source | Upstream | License class |
| --- | --- | --- |
| `agricola` | The Morpho-Syntactic Database of Mikael Agricola's Works (Turku and Kotus, via Kielipankki Korp) | research_private |
| `digar-corpora` | DIGAR corpus of freely usable publications (National Library of Estonia) | attribution |
| `erab` | ERAB — Eesti regilaulude andmebaas (the Estonian runosong database) | research_private |
| `erzya-nt-1821` | Erzya New Testament 1821–1827 (EMERALD) | attribution |
| `giellalt-corpus` | GiellaLT corpora — Sámi, Meänkieli and Kven text (Giellatekno and Divvun) | attribution |
| `giellalt-dicts` | GiellaLT dictionaries — Livonian, Votic, Veps, Livvi, Komi, Udmurt, Erzya, Moksha, Mari and the Saami languages (UiT Giellatekno/Divvun) | attribution |
| `hgds` | HGDS — the Old Hungarian codices (Hungarian Generative Diachronic Syntax, via HistCorp) | attribution |
| `inel-enets` | INEL Enets Corpus (Universität Hamburg) | nc |
| `inel-kamas` | INEL Kamas Corpus (Universität Hamburg) | nc |
| `inel-nenets` | INEL Nenets Corpus (Universität Hamburg) | nc |
| `inel-nganasan` | INEL Nganasan Corpus (Universität Hamburg) | nc |
| `inel-selkup` | INEL Selkup Corpus (Universität Hamburg) | nc |
| `liv4ever` | liv4ever — the Livonian parallel corpus (tartuNLP) | nc |
| `mordvin-folk-poetry` | Mordwinische Volksdichtung I–VIII (EMERALD-FELT) | nc |
| `nytud-uralic` | Uralic old texts of the Budapest Research Institute for Linguistics — Munkácsi and Wichmann (Udmurt), Paasonen and Steinitz (Khanty), Lehtisalo (Nenets) | research_private |
| `omagyar` | Ómagyar korpusz — the Old Hungarian minor texts, medieval letters and Middle Hungarian New Testaments (MGTSZ, Research Institute for Linguistics) | attribution |
| `paasonen-mw` | H. Paasonens Mordwinisches Wörterbuch (EMERALD XML) | attribution |
| `skvr` | SKVR — Suomen Kansan Vanhat Runot (the Old Poems of the Finnish People) | attribution |
| `tartu-livonian` | Tartu Ülikooli liivi keele korpus — the University of Tartu Livonian corpus (Norvik, Tuisk 2024) | attribution |
| `ud` | Universal Dependencies treebanks | nc |
| `uralex` | UraLex — Uralic basic vocabulary with cognate and loanword information (lexibank/uralex CLDF v2.0) | attribution |
| `vakk` | VAKK — Vana kirjakeele korpus, the Corpus of Old Written Estonian (University of Tartu) | nc |
| `vks` | VKS — Vanhan kirjasuomen korpus, the Corpus of Old Literary Finnish (Kotus, via Kielipankki Korp) | attribution |
| `vnsk` | VNSK — Varhaisnykysuomen korpus, the Corpus of Early Modern Finnish (Kotus, via Kielipankki Korp) | attribution |
| `westoldturkic` | West Old Turkic — Turkic loanwords in Hungarian (Róna-Tas & Berta 2011, CLDF) | attribution |
| `wiktionary-chm-pro` | Wiktionary Proto-Mari — kaikki.org machine-readable extract | attribution |
| `wiktionary-et` | Wiktionary Estonian — kaikki.org machine-readable extract | attribution |
| `wiktionary-hu` | Wiktionary Hungarian — kaikki.org machine-readable extract | attribution |
| `wiktionary-izh` | Wiktionary Ingrian — kaikki.org machine-readable extract | attribution |
| `wiktionary-kca-pro` | Wiktionary Proto-Khanty — kaikki.org machine-readable extract | attribution |
| `wiktionary-koi` | Wiktionary Komi-Permyak — kaikki.org machine-readable extract | attribution |
| `wiktionary-kpv` | Wiktionary Komi-Zyrian — kaikki.org machine-readable extract | attribution |
| `wiktionary-krl` | Wiktionary Karelian — kaikki.org machine-readable extract | attribution |
| `wiktionary-lud` | Wiktionary Ludian — kaikki.org machine-readable extract | attribution |
| `wiktionary-mdf` | Wiktionary Moksha — kaikki.org machine-readable extract | attribution |
| `wiktionary-mhr` | Wiktionary Eastern Mari — kaikki.org machine-readable extract | attribution |
| `wiktionary-mns-cen` | Wiktionary Central Mansi — kaikki.org machine-readable extract | attribution |
| `wiktionary-mns-nor` | Wiktionary Northern Mansi — kaikki.org machine-readable extract | attribution |
| `wiktionary-mns-pro` | Wiktionary Proto-Mansi — kaikki.org machine-readable extract | attribution |
| `wiktionary-mrj` | Wiktionary Western Mari — kaikki.org machine-readable extract | attribution |
| `wiktionary-myv` | Wiktionary Erzya — kaikki.org machine-readable extract | attribution |
| `wiktionary-nio` | Wiktionary Nganasan — kaikki.org machine-readable extract | attribution |
| `wiktionary-olo` | Wiktionary Livvi — kaikki.org machine-readable extract | attribution |
| `wiktionary-se` | Wiktionary Northern Sami — kaikki.org machine-readable extract | attribution |
| `wiktionary-sel-pro` | Wiktionary Proto-Selkup — kaikki.org machine-readable extract | attribution |
| `wiktionary-sjd` | Wiktionary Kildin Sami — kaikki.org machine-readable extract | attribution |
| `wiktionary-sje` | Wiktionary Pite Sami — kaikki.org machine-readable extract | attribution |
| `wiktionary-sju` | Wiktionary Ume Sami — kaikki.org machine-readable extract | attribution |
| `wiktionary-sma` | Wiktionary Southern Sami — kaikki.org machine-readable extract | attribution |
| `wiktionary-smi-pro` | Wiktionary Proto-Sami — kaikki.org machine-readable extract | attribution |
| `wiktionary-smj` | Wiktionary Lule Sami — kaikki.org machine-readable extract | attribution |
| `wiktionary-smn` | Wiktionary Inari Sami — kaikki.org machine-readable extract | attribution |
| `wiktionary-sms` | Wiktionary Skolt Sami — kaikki.org machine-readable extract | attribution |
| `wiktionary-udm` | Wiktionary Udmurt — kaikki.org machine-readable extract | attribution |
| `wiktionary-urj-fin-pro` | Wiktionary Proto-Finnic — kaikki.org machine-readable extract | attribution |
| `wiktionary-urj-mdv-pro` | Wiktionary Proto-Mordvinic — kaikki.org machine-readable extract | attribution |
| `wiktionary-urj-pro` | Wiktionary Proto-Uralic — kaikki.org machine-readable extract | attribution |
| `wiktionary-vep` | Wiktionary Veps — kaikki.org machine-readable extract | attribution |
| `wiktionary-vot` | Wiktionary Votic — kaikki.org machine-readable extract | attribution |
| `wiktionary-vro` | Wiktionary Võro — kaikki.org machine-readable extract | attribution |
| `wiktionary-yrk-tun` | Wiktionary Tundra Nenets — kaikki.org machine-readable extract | attribution |
<!-- nabu:skill-sources:end -->

## What the shelves hold

- `digar-corpora` — DIGAR corpus of freely usable publications (National Library of Estonia)
- `uralex` — UraLex 2.0, the Uralic basic-vocabulary dataset of Kaj Syrjänen, Mervi de Heer, Outi Vesakoski and colleagues, in its lexibank CLDF edition: 313 basic meanings across 27 Uralic languages — Finnish, Estonian, Karelian, Votic, the Saami languages, Erzya, Mari, Komi, Udmurt, Hungarian, Mansi, Nenets, Selkup, Nganasan — grouped into 3,792 cognate sets, with Proto-Uralic reconstructions where the etymological dictionaries give one and the loanwords with their donor language and certainty. CC BY 4.0.
- `vakk` — VAKK, the Corpus of Old Written Estonian (Vana kirjakeele korpus) of the University of Tartu. It holds every surviving Estonian text of the fifteenth and sixteenth centuries — marginal notes, the Kullamaa prayers, the 1535 Wanradt–Koell catechism — most seventeenth-century prints and Georg Müller's manuscript sermons (1600–06), Heinrich Stahl's handbooks and postils, the 1715 New Testament and the 1739 Bible, a selection of later prints, German writings about Estonian (grammars from Stahl and Gutslaff to Hupel and Wiedemann, histories), the Moravian Brethren manuscripts, and some 2,850 parish-court protocols of the 1860s–1890s. North and South Estonian, in the original spelling; the older texts carry modern-Estonian lemmas and word-form tags. CC BY-NC, academic non-commercial use.
- `vks` — VKS, the Corpus of Old Literary Finnish (Vanhan kirjasuomen korpus) of the Institute for the Languages of Finland, distributed by the Language Bank of Finland. It holds the written Finnish of 1543–1810 whole — every work of Mikael Agricola, the first complete Finnish Bible (1642), the hymnals of Hemminki of Masku (1605) and of 1701, the laws and decrees of the Swedish realm in Finnish, the sermons of Laurentius Petri and the 17th and 18th centuries, the almanacs of 1705–1809, Antti Lizelius' newspaper, and the prints of Ganander, Frosterus and Björkqvist — transcribed from the original prints, with the abbreviations the printers left completed. EUPL 1.2.
- `westoldturkic` — West Old Turkic: Turkic Loanwords in Hungarian by András Róna-Tas and Árpád Berta (2011), as the CLDF dataset extracted by LoanpyDataHub (Zenodo, version 2.0). It is a dictionary of 480 reconstructed etyma of West Old Turkic, the r-Turkic (Bolgar-type) branch that Hungarian borrowed from. Each etymon is traced down its Hungarian descent (Early and Late Ancient, Old and modern Hungarian), with the borrowing step marked, the phonemic segments given and the Hungarian first-attestation year recorded. CC BY 4.0.
- `wiktionary-et` — English Wiktionary's Estonian lexicon, as extracted by kaikki.org (wiktextract, Tatu Ylonen): 13,549 entries with sense glosses, the etymology chains Wiktionary records and the descendants each word left in later languages; the library's first Estonian material. CC BY-SA and GFDL, as Wiktionary.
- `wiktionary-smi-pro` — English Wiktionary's Proto-Samic reconstructions: about 1,840 reconstructed words of the ancestor of the nine Sámi languages, from South Sámi to Kildin and Ter. Each carries its Proto-Uralic or Proto-Finnic etymon or its Germanic loan source, and descendant trees into the daughter languages. It gives the library its first Sámi comparative lexicon. Licence: CC BY-SA and GFDL (Wiktionary, via kaikki.org's wiktextract extraction).
- `wiktionary-urj-fin-pro` — English Wiktionary's Proto-Finnic reconstructions: about 3,200 reconstructed words of the common ancestor of Finnish, Estonian, Võro, Votic, Ingrian, Karelian, Veps and Livonian. Each carries its Proto-Uralic or Proto-Finno-Permic etymon, or its Germanic or Baltic loan source, and a full descendant tree into the modern Finnic languages: the densest Uralic crosswalk in the library. The UraLex cognate sets beside it cover basic vocabulary across the family. Licence: CC BY-SA and GFDL (Wiktionary, via kaikki.org's wiktextract extraction).
- `wiktionary-urj-pro` — English Wiktionary's Proto-Uralic reconstructions: about 670 reconstructed words of the ancestor of the Finnic, Sámi, Mordvinic, Mari, Permic, Ugric and Samoyedic languages. Entries carry descendant trees into the branch reconstructions and modern languages, and the early Indo-Iranian loans. With the Proto-Finnic and Proto-Samic shelves it forms the library's Uralic reconstruction ladder. Licence: CC BY-SA and GFDL (Wiktionary, via kaikki.org's wiktextract extraction).

## Working cautions

- **Data license is not code license.** This guidance text is MIT; every passage
  carries its own `license_class` (`open`, `attribution`, `nc`, `odbl`, and — excluded
  by default — `research_private` / `restricted`). `nc` forbids commercial reuse of the
  quoted text; `attribution` and `odbl` require naming the source edition (`odbl`
  also binds derived databases to share-alike). A `credit` key, when present, must
  travel with any quotation.
- **An empty result is not absence of evidence.** Call `nabu_status` before concluding
  a text, word or form is unattested: the shelf may be unsynced on this box, the
  language may be indexed at another grain, or the class may be excluded by default.
- **Search is folded, `nabu_show` is pristine.** Matching runs over a folded form
  (case, diacritics, and per-language rules); quote only the pristine text
  `nabu_show` returns, never a search snippet or a folded phrase.
- **Lemma tiers differ in evidential weight.** `gold` lemmas are verified annotation
  and the only tier that counts as attestation; `silver` lemmas are upstream-automatic
  and always labeled; `equivalence` rows are glosses, never attestation. A lemma
  search reaches only the lemmatized minority of the corpus.
- **Dates are typed.** A document's primary dated row has a class — `artifact` (the
  object's own dating), `composition` (an attributed author-era date), `edition` (a
  print year, never the text's date), or `silver` (a tool estimate, never an upstream
  claim). Years are signed, with no year 0. Use `date_basis` to keep the classes
  apart.

## Reproducibility

Record, per claim: the passage or document `urn`, the `source` slug, its
`license_class` (and `credit` when served), the exact tool call and arguments, and the
date of the `nabu_status` snapshot the catalog answered from. Upstream editions are
revised; the urn plus the catalog date is the citation, the snippet is not.
