# pathyris-topography fixtures

Retrieved 2026-12-13 from Zenodo record 23000789 — "Pathyris Topography
Database" (Aneta Skalec, Łukasz Mikołaj Suski; published 2026-09-27,
doi:10.5281/zenodo.23000789; `versions/latest` resolves to this record):

    https://zenodo.org/api/records/23000789/files/Pathyris_Topography_Database.xlsx/content
    https://zenodo.org/api/records/23000789/files/Pathyris_Topography_Database.CSV/content
    https://zenodo.org/api/records/23000789/files/README.txt/content

Under `release/` (the adapter's workdir shape, so this README is not a
stray in it):

- `Pathyris_Topography_Database.xlsx` — the record's xlsx, checked in
  WHOLE: 207,609 bytes, sha256
  `cc22a2c7908df89dd662b69ff170c4562dc93b3ed0889333861471a304705d5a`,
  md5 `a646de2aed0970efc72f05f1fad6fff6` (= the md5 Zenodo publishes).
- `README.txt` — the record's dataset description, WHOLE (4,827 bytes,
  md5 `e13a1588a121d412bb498bba747ae945`).
- `Pathyris_Topography_Database.CSV` — the record's CSV TRIMMED to its
  first four lines (the header and records 1.1–1.3), bytes verbatim
  (cp1250; 252,345 → 1,925 bytes; md5 of the full file
  `2430b914cb55b66a23ca329f8bb18f78`).

Licence: the record's `cc-by-4.0` (Creative Commons Attribution 4.0
International), which permits redistribution with credit — credit Aneta
Skalec and Łukasz Mikołaj Suski, Pathyris Topography Database. The files
state no other terms.

## Upstream's delivery grains

| grain | count | adapter |
|---|---|---|
| the xlsx — one sheet, one table: a header row + record rows (then 793 empty formatted rows) | 374 records in 82 documents | TAKEN — documents keyed by Trismegistos text number, one passage per record |
| the CSV — the same table in cp1250 (the Demotic transliteration arrives as "?"; multi-line cells split rows) | 1 | REJECTED by rule (counted in discovery_skips) |
| README.txt — the dataset description | 1 | REJECTED by rule (counted in discovery_skips) |
| the online database (db.pathyris.iksio.pan.pl) | — | not fetched: the deposit is the dataset |

Inside the xlsx the cells' hyperlink layer is not read (its targets drift
from the visible text, which carries every Trismegistos link itself); the
one threaded comment (on the header cell) is an editors' note.

## Reconciliation

Upstream: "82 documents … 374 records". Dry parse of the whole xlsx,
2026-12-13: 82 documents / 374 passages (grc 206 · egy-Egyd 168, of
which 13 bilingual excerpts), every document dated and placed, 0
errors; the CSV and README.txt skipped by rule.
