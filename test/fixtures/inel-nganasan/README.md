# inel-nganasan fixtures

The INEL Nganasan Corpus, version 1.0 (Brykina, Gusev, Szeverényi,
Wagner-Nagy 2025), Universität Hamburg research data repository record
17419 (https://www.fdr.uni-hamburg.de/record/17419). Licence: "Creative
Commons Attribution Non Commercial Share Alike 4.0 International", "Open
Access" (the record); DC:license
https://creativecommons.org/licenses/by-nc-sa/4.0/legalcode in the corpus
catalogue.

Retrieved 2026-12-23 from `nganasan-1.0-lite.zip` (119,477,875 bytes,
https://www.fdr.uni-hamburg.de/api/files/86fcdc86-4b70-4226-8401-1c9e0a570b1d/nganasan-1.0-lite.zip)
by HTTP Range requests: the central directory, then only the members
below. The record also serves the standard (60 GB), mp3 (13 GB) and
video (78 GB) zips and the documentation PDF; none is read by the adapter.

## Delivery grains (the lite zip, 950 members)

| grain | count | taken? |
|---|---|---|
| `<genre>/<TEXT>/<TEXT>.exb` — EXMARaLDA basic transcription | 236 | **TAKEN — the document** |
| `nganasan.coma` — the corpus catalogue (476 Communications) | 1 | **TAKEN — the metadata** |
| `<TEXT>_s.exs` — segmented transcription | 236 | rejected (pinned: Sledge) |
| `<TEXT>.eaf` — ELAN export | 236 | rejected (pinned: Sledge) |
| `<TEXT>_tei.xml` — ISO/TEI export | 236 | rejected (pinned: Sledge) |
| `corpus-utilities/*.xml` — annotation panels | 2 | rejected (not pinned here; the inel-nenets fixture pins one) |
| `coma_overview.html` | 1 | rejected (not pinned: 1.2 MB, the coma's own content) |
| `documentation/INEL_Nganasan_Corpus.pdf` | 1 | rejected (not pinned: binary) |
| a Communication of the archival part, without an .exb | 240 | skipped by rule (pinned in the coma: ASS_ChND_190726_Clothes_conv) |

## Files

- `nganasan.coma` — TRIMMED: the catalogue cut to four Communications
  (three transcribed, one archival) and their four Speakers; the
  corpus-level Description kept whole.
- `flkd/KSM_080804_Djajku_flkd/KSM_080804_Djajku_flkd.exb` — whole: a
  dyurymy tale, 2008; 11 sentences.
- `flks/ChND_041213_HalaudiSjazutye_flks/ChND_041213_HalaudiSjazutye_flks.exb`
  — whole: a sitaby fragment, 2004, with the Cyrillic source (st) and its
  phonetic rendering (stl); 7 sentences.
- `nar/KBD_71_Sledge_nar/KBD_71_Sledge_nar.exb` — whole: a narrative of
  1971 from a published collection, with a word-spanning source tier
  (so); 2 sentences.
- `nar/KBD_71_Sledge_nar/…_s.exs`, `….eaf`, `…_tei.xml` — whole:
  rejected specimens.

## Reconciliation

The documentation's Table 2 (the glossed part): 236 texts, 34,872
sentences, 221,747 tokens; the zip holds 236 .exb; the coma's other 240
Communications are the archival part ("210 texts" of audio and "30
manuscripts", §2.4) without transcripts.
