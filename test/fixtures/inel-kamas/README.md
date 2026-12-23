# inel-kamas fixtures

The INEL Kamas Corpus, version 2.0 (Gusev, Klooster, Wagner-Nagy 2023),
Universität Hamburg research data repository record 13882
(https://www.fdr.uni-hamburg.de/record/13882, DOI 10.25592/uhhfdm.13882).
Licence: "Creative Commons Attribution Non Commercial Share Alike 4.0
International", "Open Access" (the record); DC:rights "CC BY-NC-SA 4.0" in
the corpus catalogue. Attribution: INEL project, Institut für
Finnougristik/Uralistik, Universität Hamburg.

Retrieved 2026-12-23 from `kamas-2.0-noaudio.zip` (84,942,035 bytes,
https://www.fdr.uni-hamburg.de/api/files/01e9d25b-19b8-4b2d-b53b-d372935f8401/kamas-2.0-noaudio.zip)
by HTTP Range requests: the central directory, then only the members
below. The record also serves `kamas-2.0.zip` (with audio, 4.1 GB),
`kamas-2.0-mp3only.zip` (493 MB) and `kamas-2.0-documentation.pdf`; none
is read.

## Delivery grains (the noaudio zip, 807 members)

| grain | count | taken? |
|---|---|---|
| `<genre>/<TEXT>/<TEXT>.exb` — EXMARaLDA basic transcription | 154 | **TAKEN — the document** |
| `kamas.coma` — the corpus catalogue (155 Communications, 9 speakers) | 1 | **TAKEN — the metadata** |
| `<TEXT>_s.exs` — segmented transcription derived from the .exb | 154 | rejected (pinned: BrushingHair) |
| `<TEXT>.eaf` — ELAN export | 154 | rejected (pinned: BrushingHair) |
| `<TEXT>_tei.xml` — ISO/TEI export | 154 | rejected (pinned: BrushingHair) |
| `<TEXT>.pdf` / `<TEXT>_4-21.pdf` — scans of the printed texts | 30 | rejected (not pinned: binary scans, 0.5–2.5 MB each) |
| `documentation/INEL_Kamas_Corpus.pdf` | 1 | rejected (not pinned: binary, 229 KB) |
| a Communication without an .exb (NN_1914_SU0233) | 1 | skipped by rule (kept in the trimmed coma) |

The four exports are the same tiers re-serialized from the .exb; the
fetch never requests their bytes (the adapter's `keep?` cone), and the
pinned specimens prove discovery ignores them.

## Files

- `kamas.coma` — TRIMMED: the corpus catalogue cut to four Communications
  (NN_1914_Prayer_flk, PKZ_196X_BrushingHair_nar,
  PKZ_196X_SU0220_rest2_misc, and the transcript-less NN_1914_SU0233) and
  the two Speakers they name; the corpus-level Description and AsocFile
  blocks kept whole. Communications and speakers are byte-identical cuts.
- `flk/NN_1914_Prayer_flk/NN_1914_Prayer_flk.exb` — whole: a prayer
  from Kai Donner's 1914 collection, with the stl tier (Klumpp's
  phonetic transcription of Donner's manuscript) and the literal German
  ltg tier; 2 sentences.
- `nar/PKZ_196X_BrushingHair_nar/PKZ_196X_BrushingHair_nar.exb` —
  whole: a short narrative by Klavdiya Plotnikova (1964–1969), with an
  nt note; 4 sentences.
- `misc/PKZ_196X_SU0220_rest2_misc/PKZ_196X_SU0220_rest2_misc.exb` —
  whole: a fragment of a tape (misc genre), with borrowing and
  code-switching tiers; 9 sentences.
- `nar/PKZ_196X_BrushingHair_nar/PKZ_196X_BrushingHair_nar_s.exs`,
  `…_tei.xml`, `….eaf` — whole: the rejected exports of the same text.

## Reconciliation

The record says 154 texts; the zip holds 154 .exb (flk 98, misc 44,
nar 11, song 1); the coma's 155th Communication has no transcript.
