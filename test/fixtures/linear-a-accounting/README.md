# linear-a-accounting fixture

Retrieved 2026-12-24 from Zenodo record 25114361 (version 0.3, published
2026-12-12): "An accounting edition of the Linear A administrative
documents", Gabriele Goi. Licence field `cc-by-4.0`.

- URL: https://zenodo.org/api/records/25114361/files/linear-a-accounting-edition-v0.3.zip/content
- Upstream zip: 445,382 bytes, md5 7d7d149e0a54f1ac041acf07bda7ca91 (the
  record's own checksum), sha256
  4621a87160df4681cdb2a6356329386057661dfb499ee4c0e9e393733a360507; one
  top folder `linear-a-accounting-edition-v0.3/`, which maps onto this
  directory.
- `README.upstream.md` is the zip's README.md, whole (renamed so this
  file can describe the fixture; the adapter does not read it).

## Delivery grains

| Grain | Rows (whole) | Taken? |
|---|---:|---|
| `data/documents.csv` | 1,418 | **the document**, one per record; passage `:summary` = the accounting paraphrase |
| `data/claims.csv` | 958 | the document's claim passages |
| `data/totals.csv`, `data/fragments.csv`, `data/mentions.csv`, `data/contested.csv`, `data/sources.csv` | 61 · 3,824 · 340 · 8 · 32 | metadata / annotations of their documents |
| `data/claims_out_of_scope.csv` | — | skipped by rule (specimen: its first row) |
| `data/sigla_cc-by-nc-sa/` | 3 files | skipped by rule — CC BY-NC-SA, SigLA-derived (specimen: its LICENSE.md) |
| `data/edition.json`, `data/records.md` | — | skipped by rule — the same data (not kept: large duplicates) |
| `inputs/`, `scripts/` | — | skipped by rule (specimen: `scripts/run_all.sh`) |

## The trim

Six records and every row that hangs off them, byte for byte (raw CSV
records, header kept): HT94 (two faces, two totals, many claims), HT13 (the
printed parser check case), HT105 (a tablet SigLA does not hold), HTWa1019
(a nodule with no entries), PH(?)31 (no context, a query in its id), KH7
(contested fraction values B and D). `contested.csv` keeps the rows naming
any of them; `sources.csv` is whole; `claims_out_of_scope.csv` keeps its
first row.
