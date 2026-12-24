# parsipy-stems fixtures

Trimmed real sample of ParsiPy's Middle Persian stem table for the
`parsipy-stems` adapter tests.

- Retrieved: 2026-12-24
- URL: https://raw.githubusercontent.com/openscilab/parsipy/3e388d8681004835dbda343653d4959bb9288371/parsipy/files/stems.csv
  (github.com/openscilab/parsipy; the commit is main HEAD and tag v0.1;
  109,156 B, header + 6,924 rows)
- Licence: the repository LICENSE, verbatim head: "MIT License /
  Copyright (c) 2025 OpenSciLab / Permission is hereby granted, free of
  charge, to any person obtaining a copy of this software and associated
  documentation files (the "Software"), to deal in the Software without
  restriction …"
- What it is: stems in transcription paired with Pahlavi spellings in
  transliteration, extracted by the ParsiPy toolkit from the Pārsīg
  Database (arXiv 2503.17810: "120 documents, 93,518 words … 4,641
  distinct lemmas"; the database itself is behind a login and is not
  taken). Machine-derived from a curated database; no meanings.

## Delivery grains (`parsipy/files/`)

| File | What it is | Taken? |
|---|---|---|
| `stems.csv` | stem ↔ spelling pairs | **taken** (two shelves) |
| `emission.csv` (681 KB), `transition.csv` | the part-of-speech tagger's probability tables | not fetched (model parameters) |
| `roots.json` (63 KB) | a bare list of transcribed roots, no spellings | not fetched |

## The trim (byte-verbatim lines, upstream order)

Upstream lines 1–30 (header and the first 29 rows: nām,ŠM; ast,AYT and
AYT'; heterograms and phonetic spellings), 449 (nām,nʾm), 498 (xrad,hlt),
681 (`xrad,` — one of the 13 rows without a spelling), 757 (xwamn,ẖmn —
not NFC upstream), 1402, 1516, 2000 (nām,nym), 2042 (`xrad,]hlt`, a
bracket kept verbatim), 2847 (`mardōm, ANŠWTAʾ` — a padded cell) and
3471 (`mardōm,ANŠWTAʾ`, the same pair unpadded), 4490 (an Avestan formula
the table lists as a stem). 40 rows → 1 skipped, 38 distinct pairs, 31
stems, 38 spellings.

## Whole-file census (2026-12-24)

6,924 rows; 13 without a spelling (each of those stems has spellings on
other rows); strings not NFC on 13 lines; after NFC and trimming 6,909
distinct pairs → 3,515 stems and 6,202 spellings. Upstream advertises no
count of its own beyond the file.

Expected first sync: `parsipy-stems` 3,515 entries, `parsipy-spellings`
6,202.
