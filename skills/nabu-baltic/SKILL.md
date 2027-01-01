---
name: nabu-baltic
description: "Methodological guidance for the baltic desk of a Nabu library (Balticist): what its sources hold, their license classes, and the cautions to observe when searching, reading and citing them through the nabu MCP tools."
license: MIT
compatibility: "Requires the nabu MCP server (`bin/nabu mcp`, read-only, stdio) over a locally built Nabu catalog; tool names are the nabu_* set (nabu_status, nabu_search, nabu_show, and the desk instruments)."
metadata:
  desk: baltic
  origin: generated
  sources: "agricola digar-corpora erab giellalt-dicts liv4ever senie skvr tartu-livonian vakk vks vnsk wiktionary-et wiktionary-izh wiktionary-krl wiktionary-lud wiktionary-olo wiktionary-vep wiktionary-vot wiktionary-vro"
---

# The Balticist — the `baltic` desk

The Balticist — the Lutheran-print littoral, Mancelius' Latvian to Agricola's Finnish.

The early vernaculars of the eastern Baltic shore, where the Reformation and the Counter-Reformation first put Baltic and Finnic languages into print: SENIE's Old Latvian (1507–1800 — the catechisms, Mancelius, Glück's Bible, the manuscript dictionaries), with the Old Literary Finnish and the Old Lithuanian, Old Prussian and Old Estonian shelves joining as their packets land.

## Sources on this desk

The class is the machine-actionable reading of each source's data license; the
verbatim upstream terms are in `docs/02-sources.md` of the Nabu repository.

<!-- nabu:skill-sources:begin — generated from config/sources/ by `rake skills:scaffold`; edit outside this block -->
| Source | Upstream | License class |
| --- | --- | --- |
| `agricola` | The Morpho-Syntactic Database of Mikael Agricola's Works (Turku and Kotus, via Kielipankki Korp) | research_private |
| `digar-corpora` | DIGAR corpus of freely usable publications (National Library of Estonia) | attribution |
| `erab` | ERAB — Eesti regilaulude andmebaas (the Estonian runosong database) | research_private |
| `giellalt-dicts` | GiellaLT dictionaries — Livonian, Votic, Veps, Livvi, Komi, Udmurt, Erzya, Moksha, Mari and the Saami languages (UiT Giellatekno/Divvun) | attribution |
| `liv4ever` | liv4ever — the Livonian parallel corpus (tartuNLP) | nc |
| `senie` | SENIE — the Corpus of Early Written Latvian (AiLab IMCS UL / Latvian Language Institute, University of Latvia) | attribution |
| `skvr` | SKVR — Suomen Kansan Vanhat Runot (the Old Poems of the Finnish People) | attribution |
| `tartu-livonian` | Tartu Ülikooli liivi keele korpus — the University of Tartu Livonian corpus (Norvik, Tuisk 2024) | attribution |
| `vakk` | VAKK — Vana kirjakeele korpus, the Corpus of Old Written Estonian (University of Tartu) | nc |
| `vks` | VKS — Vanhan kirjasuomen korpus, the Corpus of Old Literary Finnish (Kotus, via Kielipankki Korp) | attribution |
| `vnsk` | VNSK — Varhaisnykysuomen korpus, the Corpus of Early Modern Finnish (Kotus, via Kielipankki Korp) | attribution |
| `wiktionary-et` | Wiktionary Estonian — kaikki.org machine-readable extract | attribution |
| `wiktionary-izh` | Wiktionary Ingrian — kaikki.org machine-readable extract | attribution |
| `wiktionary-krl` | Wiktionary Karelian — kaikki.org machine-readable extract | attribution |
| `wiktionary-lud` | Wiktionary Ludian — kaikki.org machine-readable extract | attribution |
| `wiktionary-olo` | Wiktionary Livvi — kaikki.org machine-readable extract | attribution |
| `wiktionary-vep` | Wiktionary Veps — kaikki.org machine-readable extract | attribution |
| `wiktionary-vot` | Wiktionary Votic — kaikki.org machine-readable extract | attribution |
| `wiktionary-vro` | Wiktionary Võro — kaikki.org machine-readable extract | attribution |
<!-- nabu:skill-sources:end -->

## What the shelves hold

_No source descriptions were available when this skill was scaffolded._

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
