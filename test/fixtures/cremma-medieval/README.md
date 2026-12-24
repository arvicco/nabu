# cremma-medieval fixtures

Retrieved 2026-12-24 from https://github.com/HTR-United/cremma-medieval
(branch `main`, last push 2025-01-17, release v2.0.2), each file a whole,
byte-identical copy of
`https://raw.githubusercontent.com/HTR-United/cremma-medieval/main/<path>`.

## Upstream's delivery grains (the tree, censused 2026-12-24)

- `data/<manuscript folder>/` — fourteen folders, one per manuscript; per
  page image:
  - `<stem>.xml` — the ALTO v4 page as transcribed (279 files). **ACCEPTED**:
    the page grain, read through AltoParser; its lines are the passages.
  - `<stem>.chocomufin.xml` — the same page after the repository's CI
    rewrote every character through `table.csv` (279 files) — a derived
    normalization. **REJECTED** (skipped by rule); specimen:
    `data/kbr_9232-examensMoraux/BE-KBR00_B-18374984_0000-00-00_00_0471.chocomufin.xml`.
  - `<stem>.jpg` / `.png` — the page image (227 + 52 files, ~930 MB).
    **REJECTED** (skipped by rule, never fetched: the sparse cone takes
    `data/*/*.xml` only); no specimen is committed — the test writes a
    stand-in file to exercise the rule.
- The manuscript (the folder) is the DOCUMENT grain the adapter takes; the
  page and the line are its citation levels.
- Repository root — README.md, table.csv, CremmaLab.json, htr-united.yml,
  citation.CFF, CI scripts, badges: not in the sparse cone, not read (their
  facts are transcribed into the adapter's manuscript table).

## Files

| path | why |
|---|---|
| `data/bnf_fr_1728/btv1b84473026_f5.xml` | BnF fr. 1728 (14th c., fro): the incipit with a HeadingLine; f5 sorts before f10 |
| `data/bnf_fr_1728/btv1b84473026_f10.xml` | the same manuscript's second page — natural page order |
| `data/kbr_9232-examensMoraux/BE-KBR00_B-18374984_0000-00-00_00_0471.xml` | KBR 9232 (15th c., frm), the smallest page in the tree |
| `data/kbr_9232-examensMoraux/BE-KBR00_B-18374984_0000-00-00_00_0471.chocomufin.xml` | the rejected derived grain's specimen |
| `data/pennsylvania_codex_909-eneide/65v.xml` | Penn Codex 909 (15th c., frm): one of the tree's five empty lines (l23) |

## Reconciliation (the full tree through the adapter, 2026-12-24)

14 folders → 14 documents; 279 pages; 22,848 TextLines (htr-united.yml:
22,848 lines, 279 files, 1,851 regions — all exact) − 5 empty = 22,843
passages.
