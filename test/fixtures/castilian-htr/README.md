# castilian-htr fixtures

Retrieved 2026-12-25 from Zenodo record 8406222
(https://zenodo.org/records/8406222, doi:10.5281/zenodo.8406222, version v2,
published 2023-10-05, licence field cc-by-nc-sa-4.0; the record: "The global
licence for the dataset (except for images) is CC-BY-NC-SA"): members of its
one zip, `data_v2.zip` (2,113,156,147 bytes, 1,124 members; central directory
144,350 bytes at offset 2,113,011,775, sha256
`ae1f23be6950d0ccc0bd70e8dea408eef1180326280a1da5a5551c9b9ba4dde8`), read by
HTTP Range from
`https://zenodo.org/api/records/8406222/files/data_v2.zip/content` — the
EOCD, the directory, then three runs of adjacent members (Esc_M; Val_S/Hand_A;
two out-of-domain runs), each member inflated and length-checked against the
directory. Each file is a whole, byte-identical member at its path inside the
zip, the single top directory `data_v2/` removed. The manuscripts' identities
and dates are in the data paper (Zenodo 8340483; JDMDH,
doi:10.46298/jdmdh.10416): footnote 11, Table 1 and Table 7.

## Upstream's delivery grains (the zip's directory, read 2026-12-25)

- `corpus/in_domain/<witness>[/<Hand_X | unit_n>]/` — sixteen folders over
  eleven witnesses of the Regimiento de los príncipes (A, B, G, J, L, M, Q,
  R, S, U and the incunable Z):
  - `<stem>.xml` — the eScriptorium ALTO v4 export of one page (318).
    **ACCEPTED**: the page grain; its TextLines are the passages. Specimens
    `Esc_M/pg_12.xml` (M, 32 lines), `Val_S/Hand_A/pg_1.xml` (S, hand S1).
  - `<stem>.normalized.xml` — the graphematic copy of the same page, the
    allographs reduced by a conversion table (318). **REJECTED**, never
    fetched; specimen `Esc_M/pg_12.normalized.xml` (skipped by rule).
  - the page image (`.jpg`, `.jpeg`, `.png`, `.tif`). **REJECTED**, never
    fetched; no specimen — the test writes a stand-in.
- `corpus/out_of_domain/` — 29 ALTO pages from twenty other Castilian books
  (the paper's Table 7), their 29 `.normalized.xml` copies and images. The
  ALTO page is **ACCEPTED**; specimens `bodleian1.xml` (Tesoreto, Bodleian
  MS. Span. d. 1), `bodleian2.xml` (the Seville privilege of 1447, MS. Span.
  d. 2/1), `calila_1.xml` (Calila e Dimna, Escorial X-III-4).
- `models/` (six kraken models, ~80 MB), `corpus/*.csv|*.tsv` (character
  tables, train/dev/test lists), `paths/`, `scripts/` (with an IDE's
  `.idea/` debris), LibreOffice lock files `.~lock.*#`, `output.tsv`,
  `allographetic.txt`. **REJECTED**, never fetched (not transcriptions).
- The DOCUMENT grain the adapter takes: the witness (in-domain) or the text
  of Table 7 (out-of-domain); the page and the line are its citation levels.

## Reconciliation (the paper's own figures)

Table 1: in-domain 318 pages, 27,593 lines; 318 ALTO pages in the zip.
Table 7: out-of-domain 34 pages, 1,425 lines; the zip holds 29 pages (five
pairs of facing pages imaged as one) and its two Ordenamiento pages carry
133 lines where Table 7 counts 68. This fixture: 5 pages, 211 lines.

Re-cut: the same Range reads (the directory from the last 144,372 bytes;
each member from its local-header offset in the directory).
