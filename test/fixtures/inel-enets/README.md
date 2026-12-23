# inel-enets fixtures

The INEL Enets Corpus, version 1.1 (Shluinsky, Khanina, Wagner-Nagy
2025), Universität Hamburg research data repository record 18195
(https://www.fdr.uni-hamburg.de/record/18195; version 1.0 is record
16182). Licence: "Creative Commons Attribution Non Commercial Share Alike
4.0 International", "Open Access" (the record); DC:license
https://creativecommons.org/licenses/by-nc-sa/4.0/legalcode in the corpus
catalogue. Attribution: INEL project, Institut für Finnougristik/Uralistik,
Universität Hamburg.

Retrieved 2026-12-23 from `enets-1.1-lite.zip` (110,506,005 bytes,
https://www.fdr.uni-hamburg.de/api/files/e64c34fd-6f53-4559-bd33-3d20d08bb3f8/enets-1.1-lite.zip)
by HTTP Range requests: the central directory, then only the members
below. The record also serves the standard (13.6 GB), mp3 (4.3 GB) and
video (28 GB) zips and the documentation PDF; none is read.

## Delivery grains (the lite zip, 2,718 members)

| grain | count | taken? |
|---|---|---|
| `<genre>/<TEXT>/<TEXT>.exb` — EXMARaLDA basic transcription | 678 | **TAKEN — the document** |
| `enets.coma` — the corpus catalogue (678 Communications) | 1 | **TAKEN — the metadata** |
| `<TEXT>_s.exs` — segmented transcription | 678 | rejected (pinned: Toilet) |
| `<TEXT>.eaf` — ELAN export | 678 | rejected (pinned: Toilet) |
| `<TEXT>_tei.xml` — ISO/TEI export | 678 | rejected (pinned: Toilet) |
| `corpus-utilities/*.xml` — annotation panels | 2 | rejected (not pinned here; the inel-nenets fixture pins one) |
| `coma_overview.html` | 1 | rejected (not pinned: 1.6 MB, the coma's own content) |
| `documentation/INEL_Enets_Corpus.pdf` | 1 | rejected (not pinned: binary) |

Every Communication has a transcript (no rule skip in this corpus).

## Files

- `enets.coma` — TRIMMED: the catalogue cut to four Communications and
  their six Speakers; the corpus-level Description kept whole.
- `conv/KIP_NVP_2008_Toilet_conv/KIP_NVP_2008_Toilet_conv.exb` — whole: a
  Tundra Enets conversation of two speakers (ref-KIP / ref-NVP tiers,
  overlapping sentences); 9 sentences.
- `nar/BAP_2005_MyLife2_nar/BAP_2005_MyLife2_nar.exb` — whole: Forest
  Enets, 2005; 3 sentences (two are inaudible ((…)) segments).
- `flk/KXN_1979_Soeta_flk/KXN_1979_Soeta_flk.exb` — whole: Tundra Enets
  folklore, 1979; 7 sentences.
- `song/TZA_BZN_2010_MyFathersSong1_song/TZA_BZN_2010_MyFathersSong1_song.exb`
  — TRIMMED: one of the ten texts coded "enh; enf" (a Tundra and a Forest
  speaker), cut to its first 20 timeline points (T0–T19) with every event
  inside them; later points and events dropped, nothing else changed;
  5 sentences of 2 speakers.
- `conv/KIP_NVP_2008_Toilet_conv/…_s.exs`, `….eaf`, `…_tei.xml` — whole:
  rejected specimens.

## Reconciliation

The documentation's Table 1: 678 texts (Forest 541, Tundra 137), 54,133
sentences, 218,711 tokens; the zip holds 678 .exb; the coma 678
Communications.
