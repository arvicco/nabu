# inel-nenets fixtures

The INEL Nenets Corpus, version 1.0 (Budzisch, Wagner-Nagy 2024),
Universität Hamburg research data repository record 16518
(https://www.fdr.uni-hamburg.de/record/16518). Licence: "Creative Commons
Attribution Non Commercial Share Alike 4.0 International", "Open Access"
(the record); DC:license https://creativecommons.org/licenses/by-nc-sa/4.0/legalcode
in the corpus catalogue. Attribution: INEL project, Institut für
Finnougristik/Uralistik, Universität Hamburg.

Retrieved 2026-12-23 from `nenets-1.0-lite.zip` (34,648,270 bytes,
https://www.fdr.uni-hamburg.de/api/files/3d548b9a-8890-463d-b040-87cff2671021/nenets-1.0-lite.zip)
by HTTP Range requests: the central directory, then only the members
below. The record also serves `nenets-1.0-standard.zip` (with audio,
248 MB), `nenets-1.0-mp3.zip` and the documentation PDF; none is read.

## Delivery grains (the lite zip, 549 members)

| grain | count | taken? |
|---|---|---|
| `<genre>/<TEXT>/<TEXT>.exb` — EXMARaLDA basic transcription | 136 | **TAKEN — the document** |
| `nenets.coma` — the corpus catalogue (136 Communications, 53 speakers) | 1 | **TAKEN — the metadata** |
| `<TEXT>_s.exs` — segmented transcription | 136 | rejected (pinned: Reindeer) |
| `<TEXT>.eaf` — ELAN export | 136 | rejected (pinned: Reindeer) |
| `<TEXT>_tei.xml` — ISO/TEI export | 136 | rejected (pinned: Reindeer) |
| `corpus-utilities/*.xml` — EXMARaLDA annotation panels | 2 | rejected (pinned: gloss-panel-nenets.xml) |
| `coma_overview.html` — a rendered view of the catalogue | 1 | rejected (not pinned: 397 KB, the coma's own content) |
| `documentation/INEL_Nenets_Corpus.pdf` | 1 | rejected (not pinned: binary) |

Every Communication has a transcript (no rule skip in this corpus).

## Files

- `nenets.coma` — TRIMMED: the catalogue cut to four Communications and
  their four Speakers; the corpus-level Description kept whole.
- `flk/YaVD_1976_OldKhantysSon_flk/YaVD_1976_OldKhantysSon_flk.exb` —
  TRIMMED: the timeline cut to the points T406–T423 and the events wholly
  inside them (sentences 068–070), every kept line byte-identical. Pinned
  for its ref event "…069 (001.069)YaVD_1976_OldKhantysSon_flk.070
  (001.070)": two sentences' labels merged into one event, the next
  sentence renumbered 070 by upstream (YaEA_1976_OldWomanMarincha_flk
  has the same merge at 051/052).
- `nar/RE_197012_Reindeer_nar/RE_197012_Reindeer_nar.exb` — whole: Forest
  Nenets (Numto), recorded in Leningrad 1970; 5 sentences.
- `nar/KAP_1967_OldTent_nar/KAP_1967_OldTent_nar.exb` — whole: Tundra
  Nenets (Kanin), 1967, from a Cyrillic publication (st + stl tiers, the
  published Russian as ltr); 3 sentences.
- `el/LAF_2002_Sentences_el/LAF_2002_Sentences_el.exb` — whole: the
  corpus's one elicitation (Tundra, Kanin, 2002); 6 sentences.
- `nar/RE_197012_Reindeer_nar/…_s.exs`, `….eaf`, `…_tei.xml`,
  `corpus-utilities/gloss-panel-nenets.xml` — whole: rejected specimens.

## Reconciliation

The documentation's Table 2: 136 texts (Forest 80, Tundra 56), 10,254
sentences, 61,278 tokens; the zip holds 136 .exb; the coma 136
Communications.
