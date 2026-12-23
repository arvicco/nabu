# Glottolog languoid extract — pinned reference

`languoids.csv` is an extract of Glottolog's languoid table, read by the
ladder audit (`rake lects:ladders`, `Nabu::Ops::LectLadders`) as the outside
list of each language's historic stages.

- Source: Glottolog 5.4, `glottolog_languoid.csv.zip`
  (https://zenodo.org/records/24104033/files/glottolog_languoid.csv.zip,
  listed on https://glottolog.org/meta/downloads)
- Retrieved: 2026-12-23
- sha256 of the zip: 74a6874c4945ca5f9ac2157bcd97d1adf142290e30cd7b854d212648458d15ee
  (the pin in `Nabu::Ops::LectLadders::GLOTTOLOG_SHA256`)
- Licence: CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/), as
  stated in the download's README.txt
- Cite as: Hammarström, Harald & Forkel, Robert & Haspelmath, Martin &
  Bank, Sebastian. 2026. Glottolog 5.4. Leipzig: Max Planck Institute for
  Evolutionary Anthropology. https://doi.org/10.5281/zenodo.18840935

## What the extract keeps

Five of the table's columns (`id, parent_id, level, iso639P3code, name`),
unchanged, for:

- every ancestor of a languoid the lect registry maps to (by `glottocode:`,
  by its ISO 639-3 code, or by a codemap alias onto it);
- every language- or dialect-level child of such an ancestor, and every one
  below the languoid of a non-family registry anchor (or below a kept
  stage), when its name carries a period word or a date, or when its ISO
  639-3 code is of the historical class (Language_Type H in the instance's
  pinned ISO table).

The Bookkeeping pseudo-family (retired and duplicate codes) is left out.

## Re-pin

Download the zip afresh, unzip it, run
`rake 'lects:ladders_pin[path/to/languoid.csv]'` (a local read against the
instance's registry), and update the version, date and sha256 above and in
the constant. A registry anchor added after the pin that the extract cannot
place is listed by the audit as outside the extract until the next re-pin.
