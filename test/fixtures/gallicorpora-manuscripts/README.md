# gallicorpora-manuscripts fixtures

Retrieved 2026-12-25 from https://github.com/Gallicorpora/HTR-MSS-15e-Siecle
(branch `main`, commit 707a106f, 2023-10-04), kept under `repo/` (the
adapter's workdir). The pages are whole, byte-identical copies of
`https://raw.githubusercontent.com/Gallicorpora/HTR-MSS-15e-Siecle/main/<path>`;
the two TEI files are TRIMMED to their header (everything through
`</teiHeader>`, then `</TEI>`): the adapter reads the header only, and the
bodies (300 KB–1.1 MB) are derived copies of the pages.

## Upstream's delivery grains (the tree at main, censused 2026-12-25)

- `data/<ark>.xml` — a TEI file per item built by the project's alto2tei,
  its header filled from the BnF catalogue (title, date, shelfmark). 11 files.
  **READ** for the header (the item table); the body is not parsed.
- `data/<ark>.txt` — a derived plain-text copy of the pages (11).
  **REJECTED** (skipped by rule; not in the sparse cone).
- `data/<ark>/` — 11 folders, one per manuscript (the DOCUMENT grain); per page:
  - `<ark>_f<view>.xml` — the ALTO v4 page as transcribed (85). **ACCEPTED**.
  - `<ark>_f<view>.chocomufin.xml` — the CI's character-table rewrite of the
    page (85, derived). **REJECTED** (skipped by rule; specimen committed).
  - `<ark>_f<view>.jpg` — the page image (85). **REJECTED** (skipped by rule,
    never fetched); the test writes a stand-in.
- Repository root (README.md, LICENSE, htr-united.yml, CITATION.cff,
  table.csv, alto2tei/, CI workflows, badges): not in the cone, not read.

## Upstream's own count

htr-united.yml: 5,937 lines over 85 files. The full tree through the adapter
(2026-12-25): 11 documents, 85 pages, 5,937 TextLines, none empty → 5,937
passages.

## Licence

LICENSE: "CC0 1.0 Universal". htr-united.yml: `license: name: CC-BY 4.0,
url: https://creativecommons.org/licenses/by/4.0/`. Every TEI header:
`<availability status="restricted" n="cc-by">` with the CC BY 4.0 URL. The
stricter, CC BY 4.0, is taken.

## Files

| path | why |
|---|---|
| `repo/data/btv1b10549431k.xml` | TEI header (trimmed): BnF fr. 1376, dated 1285-1315 → fro |
| `repo/data/btv1b10549431k/btv1b10549431k_f197.xml` | its first page |
| `repo/data/btv1b10549431k/btv1b10549431k_f197.chocomufin.xml` | REJECTED specimen: the CI's character-table rewrite |
| `repo/data/btv1b84260029.xml` | TEI header (trimmed): BnF fr. 185, the catalogue record not found → undated, frm |
| `repo/data/btv1b84260029/btv1b84260029_f271.xml` | its first page |
