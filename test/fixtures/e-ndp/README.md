# e-ndp fixtures

Retrieved 2026-12-25 from Zenodo record 7575693
(https://zenodo.org/records/7575693, doi:10.5281/zenodo.7575693, published
2023-02-02, version 1.0, licence field cc-by-4.0): members of its one zip,
`e-NDP_dataset.zip` (913,791,912 bytes, 1,031 members; central directory
94,385 bytes at offset 913,697,505, sha256
`6a6947ee9a5577f468d73daa5f2fb1d92336773db288e27adacc9e864086f809`), read by
HTTP Range from
`https://zenodo.org/api/records/7575693/files/e-NDP_dataset.zip/content` —
the EOCD, the directory, then the page_xml/ run (bytes
905,265,614–912,535,254) in one request, each member inflated and
length-checked against the directory. Each file is a whole, byte-identical
member at its path inside the zip.

## Upstream's delivery grains (the zip's directory, read 2026-12-25)

The zip has two top directories (no single top to strip):

- `HTR_Ground-Truth/page_xml/` — 512 PAGE 2019 files exported from
  eScriptorium, one per page image; they lie together at the zip's end.
  **ACCEPTED**: the page grain; its TextLines are the passages. Four ways of
  naming a page, one specimen each:
  - `FRAN_0393_<n>_L.xml` (458) — the Archives nationales image number;
    specimens `FRAN_0393_09141_L.xml`, `FRAN_0393_09488_L.xml` (both LL 105);
  - `<n>_Main_frame.xml` (14) — LL 108A; specimen `0003_Main_frame.xml`;
  - `<n>_Left.xml` / `<n>_Right.xml` (20) — LL 125; specimen `0001_Left.xml`
    (the 1492 session electing the bishop of Paris);
  - `LL123_<n>_Left.xml` / `_Right.xml` (20) — LL 123–124; specimen
    `LL123_0004_Right.xml`.
- `HTR_Ground-Truth/page_xml/desktop.ini` — Windows folder debris (UTF-16
  file-name aliases). Lies inside the page run, so it is read with it;
  **REJECTED**, skipped by rule; specimen committed.
- `HTR_Ground-Truth/images/` — the 512 page images (~905 MB). **REJECTED**,
  never fetched; no specimen is committed — the test writes a stand-in.
- `images_docs/` — the layout ontology and learning-curve images, the
  transcription guideline PDF and `GT-layout_list.txt` (the 364 pages with
  layout annotation; it names pages, not registers). **REJECTED**, never
  fetched by the adapter (read once while surveying).
- The REGISTER is the document grain the adapter takes (the record's 26
  registers, AN LL 105–128); the page and the line are its citation levels.
  The register is read from the page's name against the project's own
  volume table (github.com/chartes/e-NDP_HTR_benchmark,
  `No_Sketch_Engine/other_stuff/endp_volumes`), the PAGE files naming none.

## Reconciliation (the record's own figures)

The record: 512 pages, 2,448 annotated regions, 34,231 lines. The 512 PAGE
files: 34,231 TextLines (exact), 33,767 non-empty; typed regions block 833,
liste 431, Date 448, entrée 205, numérotation 531 (exact). 25 registers carry
pages (LL 120 none). This fixture: 5 pages, 290 TextLines, none empty.

Re-cut: the same Range reads (the directory from the last 94,407 bytes;
each member from its local-header offset in the directory).
