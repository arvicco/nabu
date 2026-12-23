# rp-byzantine fixtures

Real samples of the Robinson–Pierpont Byzantine text, retrieved 2026-12-23
from https://github.com/byztxt/byzantine-majority-text at commit
`ec71074459e13b7ef9c3831fcc804d5e364f2dfc` (release v4.0.0, 2026-11-26),
raw files `https://raw.githubusercontent.com/byztxt/byzantine-majority-text/<commit>/<path>`.
The tree mirrors upstream's paths, as the sparse fetch lands them in
`canonical/rp-byzantine/`.

## Licence

`LICENSE` (whole): "THIS REPOSITORY, INCLUDING CODE AND TEXTUAL CONTENTS, IS
IN THE PUBLIC DOMAIN." followed by the CC0 1.0 Universal legal code.

## Delivery grains upstream serves

- `editions/<edition>/` for four editions: `rp2005` and `rp2018` (the
  official prints), `rp2005-2019` (the 2019 revision of the 2005 line) and
  `rp2018-2023` (the current text: the 2018 edition with the 2023
  adjustments). Only `rp2018-2023` is fetched; the other three never reach
  `canonical/`.
- Inside an edition:
  - `csv/accented/no-variants/<BOOK>.csv` — **accepted as the document**:
    27 books plus the two appendix sections `PA.csv` (the Pericope
    Adulterae) and `ACT24.csv` (Acts 24:6–8, the longer reading);
  - `csv/accented/with-variants/<BOOK>.csv` — read as a sidecar (the
    verse's variant notes, the `apparatus` annotation);
  - `csv/strongs/with-parsing/<BOOK>.csv` — read as a sidecar (Strong's
    numbers and parsings, the `tokens` annotation);
  - `csv/unaccented/`, `csv/strongs/no-parsing/` — rejected (lesser views);
  - `tei/accented/`, `tei/unaccented/` with `BYZ/byz.xml` (the whole New
    Testament in one file) — rejected (the same text in TEI);
  - `manifest.json`, `README.md` — rejected (provenance, documentation).
- Outside `editions/`: `data/raw/` (the Beta-code inputs and the print
  archives), the two print PDFs, `essay/`, `reports/`, `docs/`, `src/`,
  `tests/`, `SPECS/` — never fetched.

## Files here

Accepted grain and its sidecars:

- `3JO.csv` in all three views, whole (14 verses; 1:4 carries an `NA27`
  note).
- `MAT.csv` (Matthew 1:1–6; 1:6 has a mid-verse ¶), `ACT.csv` (Acts
  8:35–39; 8:37 is the empty record), `2TI.csv` (2 Timothy 2:1–7; 2:6 has
  a double parsing) in all three views: the real header row and the named
  verse rows, byte-identical.
- `PA.csv` and `ACT24.csv` in both accented views, whole (the appendices
  have no tagged view).

One specimen per rejected grain: `csv/unaccented/3JO.csv`,
`csv/strongs/no-parsing/3JO.csv`, `tei/accented/3JO.xml`,
`tei/unaccented/3JO.xml` (whole); `tei/accented/BYZ/byz.xml` and
`tei/unaccented/BYZ/byz.xml` (trimmed: the header through the first verse,
then the file's own closing lines); `manifest.json` and `README.md` of the
edition (whole); `LICENSE` (whole). The adapter test asserts all nine are
skipped by rule.

## Reconciliation

The edition README states "7972 accented CSV rows and 7957
unaccented/Strong's CSV rows, each with four empty rows". A dry parse of
the full edition (2026-12-23): 29 documents, 7,968 passages (7,972 rows
less the 4 empty records: Luke 17:36, Acts 8:37, 15:34, 24:7), 140,149
tokens, 7,532 variant notes; every non-empty book verse paired its
accented and tagged words one for one.
