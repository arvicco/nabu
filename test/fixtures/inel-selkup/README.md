# inel-selkup fixtures

The INEL Selkup Corpus, version 2.0 (Brykina, Orlova, Wagner-Nagy 2021),
Universität Hamburg research data repository record 9754
(https://www.fdr.uni-hamburg.de/record/9754, DOI 10.25592/uhhfdm.9754).
Licence: "Creative Commons Attribution Non Commercial Share Alike 4.0
International", "Open Access" (the record); DC:rights "CC BY-NC-SA 4.0"
in the corpus catalogue.

Retrieved 2026-12-23 from `selkup-2.0-noaudio.zip` (2,136,536,614 bytes,
https://www.fdr.uni-hamburg.de/api/files/c55a7c68-a103-4691-bff0-984d36bd015c/selkup-2.0-noaudio.zip)
by HTTP Range requests: the central directory, then only the members
below. The record has no lite package; it also serves `selkup-2.0.zip`
(with audio, 4.8 GB), `selkup-2.0-mp3only.zip` and the documentation PDF.

## Delivery grains (the noaudio zip, 1,889 members)

| grain | count | taken? |
|---|---|---|
| `<genre>/<TEXT>/<TEXT>.exb` — EXMARaLDA basic transcription | 352 | **TAKEN — the document** |
| `selkup.coma` — the corpus catalogue (395 Communications) | 1 | **TAKEN — the metadata** |
| `<TEXT>.pdf` — scans of Kuzmina's notebook pages | 352 | rejected (not pinned: binary, 0.5–1 MB each) |
| `<TEXT>_s.exs` — segmented transcription | 352 | rejected (pinned: Lice) |
| `<TEXT>_tei.xml` — ISO/TEI export | 352 | rejected (pinned: Lice) |
| `<TEXT>.eaf` — ELAN export | 73 | rejected (pinned in inel-enets / inel-nenets; none for the texts here) |
| `<TEXT>.flextext` — FLEx export | 6 | rejected (pinned: Lovesong's, alone in its directory) |
| a Communication without an .exb (non-glossed texts, recordings) | 43 | skipped by rule (pinned in the coma: AGS_1964_HeroAndDragon2_flk) |

## Files

- `selkup.coma` — TRIMMED: the catalogue cut to four Communications
  (three transcribed, one without a transcript) and their four Speakers;
  the corpus-level Description kept whole.
- `nar/PVD_1964_Lice_nar/PVD_1964_Lice_nar.exb` — whole: Southern (Chaya),
  1964, with an nt note; 3 sentences.
- `flk/KAI_1965_OldWitch_flk/KAI_1965_OldWitch_flk.exb` — whole: Northern
  (Taz), 1965; 3 sentences.
- `nar/SGP_196X_Cow_nar/SGP_196X_Cow_nar.exb` — whole: Central (Tym),
  dated "1965(?)"; 5 sentences.
- `nar/PVD_1964_Lice_nar/…_s.exs`, `…_tei.xml`,
  `song/PFN_1964_Lovesong_song/PFN_1964_Lovesong_song.flextext` — whole:
  rejected specimens.

## Reconciliation

The documentation (§2.5): "352 transcripts with glossing (102 folklore,
205 narrative, 27 translations, 13 songs, 5 conversations)", 14,509
sentences, 81,498 words; the zip holds 352 .exb; the coma's other 43
Communications carry no transcript.
