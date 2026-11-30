# drat fixtures

Retrieved 2026-11-30 from Zenodo record 5967736 — "Database of Ritual and
Alchemical Texts" (Olivier Dufault; version 1, published 2022-02-04,
doi:10.5281/zenodo.5967736; `versions/latest` resolves to this record):

    https://zenodo.org/api/records/5967736/files/DRAT.xlsx/content

`release/DRAT.xlsx` — the record's ONLY file, checked in WHOLE (under
`release/`, the adapter's workdir shape, so this README is not a stray in
it): 916,480 bytes,
sha256 `5b1eaacf67d4f48f1d7d8452a2c9ba7ddcf30e180759a23a0dde75702a8efb04`,
md5 `6ba48878c5a01e1a3ae84fe979abb23e` (= the md5 Zenodo publishes).
Licence: the record's `cc-by-4.0` (Creative Commons Attribution 4.0
International), which permits redistribution with credit — credit Olivier
Dufault, DRAT v1. The workbook states no other terms.

## Upstream's delivery grains

The record serves one file. Inside the workbook (an xlsx = a zip of XML
parts, read through `Nabu::Xlsx`):

| grain | count | adapter |
|---|---|---|
| sheet `DRAT` — two header rows (the column-group banner, the column names) + recipe rows | 1,362 recipes | TAKEN — grouped by their "Manuscript/Edition No." into 501 item documents (metadata only) |
| sheet `Info` — summary, source editions, discarded recipes, abbreviations | 1 | REJECTED by rule (documentation; counted in discovery_skips) |
| `xl/media/image1.jpeg` — an embedded picture | 1 | never read |

Since the fixture is the whole pinned file, the specimen of every grain —
taken and rejected — is in it.

## Reconciliation

Upstream advertises "440 ritual and alchemical texts". The DRAT sheet's
"Distinct Manuscripts" column carries exactly 440 marks, on 439 items
(Meyer and Smith 112 is marked on two of its rows); the other 62 items are
unmarked — 61 Borghouts spells upstream counts with a neighbouring item,
and P.Kell.G. I.85b (with 85a). Dry parse of the file, 2026-11-30: 501
documents, 0 passages, 1,362 recipes, 294 dated by their century weights,
83 with an alleged provenance, 0 errors; 1 skipped by rule (Info), 0
unrecognized.
