# kytexts fixtures — Kolyma Yukaghir Texts

Retrieved 2026-12-23 from github.com/kytexts/kytexts.github.io at commit
`a4cec835d3ad7bd202e4bd596616e9ca116d9b84` (main; last push 2024-03-13),
raw files over https://raw.githubusercontent.com/kytexts/kytexts.github.io/<commit>/.
Site: https://kytexts.github.io (data page `data.html`).

License: the repository's `LICENSE` is the CC0 1.0 Universal legal code
("Creative Commons Legal Code / CC0 1.0 Universal"); GitHub reports CC0-1.0.

## Delivery grains (everything the repository serves)

- `KYT_all.csv` (965,658 B, sha256 `907f6e42…4c8ad9f17`) — ACCEPTED. Tab-separated,
  no header, one row per sentence: `<n>_<text id>`, Latin transcription,
  segmented transcription, English gloss, Cyrillic transcription, Russian,
  English and Japanese translations, page/item in Nagasaki (2015). 2,849 rows,
  35 text ids. Document = text, passage = sentence.
- `metadata.txt` (7,252 B) — the text list, one line per text (id, title,
  "Recorded on … from …, in the village of …"): read as metadata. Kept whole.
- `KYT_all_sf.txt` (1,091,175 B) — REJECTED: the same rows in SIL Standard
  Format. Specimen: the nine records of text 28 (SAV20060829T2_28), verbatim.
- `Nagasaki_2015_Materials_of_the_Language_of_Kolyma_Yukaghir.pdf`,
  `Nagasaki_2023_KolymaYukaghirTexts.pdf` — the printed books; outside the
  fetch cone (never fetched), so no specimen.
- `*.html`, `KYTall_to_sf` (the awk script that writes the SFM file),
  `README.md`, `.gitignore` — site and machinery, not grains.

## Kept texts (all rows of each, file order, bytes verbatim)

- `ShAG19970727T2_01` — text 1, 28 sentences, Kolymskoe 1997; ends on a Russian
  code-switch written with underscores (`kakoj_malen'kij_da?`).
- `ShAG20021022T4_17` — text 17, 35 sentences; its id names a 2002-10-22 session
  while the text list says "Recorded on 16 August 2003" (text 18's date).
- `SAV20060829T2_28` — text 28, 9 sentences, Nelemnoe 2006 (the shortest text).

Recipe: `grep -E "^[0-9]+_(ShAG19970727T2_01|ShAG20021022T4_17|SAV20060829T2_28)\t" KYT_all.csv`.

## Upstream count reconciliation

The data page lists 35 texts; the table carries 2,849 sentence rows over the
same 35 ids, each named by `metadata.txt`. Full dry parse 2026-12-23:
35 documents, 2,849 passages, 0 errors; 1 grain skipped by rule (the SFM file).
