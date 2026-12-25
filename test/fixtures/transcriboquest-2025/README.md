# transcriboquest-2025 fixtures

Retrieved 2026-12-25 from Zenodo record 17062963
(https://zenodo.org/records/17062963, doi:10.5281/zenodo.17062963, published
2025-09-05, licence field cc-by-4.0): members of its one zip,
`TranscriboQuest25_MedVernacReligio.zip` (61,486,845 bytes, 110 members),
read by HTTP Range from
`https://zenodo.org/api/records/17062963/files/TranscriboQuest25_MedVernacReligio.zip/content`
— the directory from the zip's tail, then each member's local header and
compressed bytes, inflated and length-checked against the directory. Each
file is a whole, byte-identical member at its path inside the zip.

## Upstream's delivery grains (the zip's directory, read 2026-12-25)

- `TranscriboQuest25_MedVernacReligio/data/<manuscript folder>/` — seven
  folders, one per manuscript (the folder name ends in the export's
  timestamp):
  - `<stem>.xml` — the eScriptorium ALTO v4 export of one page (18 in
    all). **ACCEPTED**: the page grain; its TextLines are the passages.
  - `METS.xml` — one per folder (7): the page images and the ALTO
    exports, page by page. **READ, NOT A DOCUMENT** (skipped by rule):
    it gives the page order. Specimens:
    `data/ria_ms_23_e_25_alto_202509050823/METS.xml`,
    `data/bnf_ms_fr_818_alto_202509050824/METS.xml`.
  - `<stem>.jpg` — the page image (~60 MB in all). **REJECTED**, never
    fetched (the Range read keeps XML only); no specimen is committed — the
    test writes a stand-in to exercise the rule.
- `TranscriboQuest25_MedVernacReligio/README.md` — the deposit's README
  (the manuscript table, the guidelines, the metrics). Fetched; **skipped
  by rule** (its facts are transcribed into the adapter's table).
  `README.pdf` (the same, 659 KB) — never fetched.
- `__MACOSX/…` AppleDouble resource forks (`._<name>`, 52) and `.DS_Store`
  files (2) — macOS archive debris. **REJECTED**, never fetched; specimen:
  `__MACOSX/TranscriboQuest25_MedVernacReligio/data/ria_ms_23_e_25_alto_202509050823/._Page5.xml`.
- The manuscript (the folder) is the DOCUMENT grain the adapter takes; the
  page and the line are its citation levels.

## Files

| path (under `TranscriboQuest25_MedVernacReligio/`) | why |
|---|---|
| `README.md` | the record facts; skipped by rule |
| `data/ria_ms_23_e_25_alto_202509050823/Page5.xml` | RIA 23 E 25 (Lebor na hUidre), the Amra: 107 TextLines, 6 empty; an uncorrected machine reading (declared on the document) |
| `data/ria_ms_23_e_25_alto_202509050823/METS.xml` | its METS |
| `data/bnf_ms_fr_818_alto_202509050824/btv1b10507337z_f29.xml` | BnF fr. 818, Old French verse, 73 lines; its METS lists f29 then f30 (f30 not committed) |
| `data/bnf_ms_fr_818_alto_202509050824/METS.xml` | its METS |
| `data/kb_ms_se_a110_alto_202509050821/st_bar_2.xml` | KB A 110, Old Swedish, 27 lines with the small antiphon a̶; no METS committed (natural order) |
| `../__MACOSX/…/._Page5.xml` | the rejected archive-debris specimen |

## Reconciliation (the deposit's own figures)

README metrics: 18 documents (= the 18 ALTO pages in the directory), 74
regions, 1,279 lines, 11,365 words, 59,696 characters. The adapter yields
7 documents (one per folder) and 1,279 TextLines less the empty ones; the
README's per-manuscript line column sums to 1,033 (RIA: 19 against 107 on
the page).

Re-cut: the same Range reads (the directory from the last 65,557 bytes;
each member from its local-header offset in the directory).
