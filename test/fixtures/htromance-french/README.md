# htromance-french fixtures

Retrieved 2026-12-25 from https://github.com/HTRomance-Project/medieval-french
(branch `main`, last push 2025-01-22), each file a whole, byte-identical
copy of `https://raw.githubusercontent.com/HTRomance-Project/medieval-french/main/<path>`, kept under `repo/` (the adapter's workdir) so
that upstream's own README.md does not collide with this one.

## Upstream's delivery grains (the tree at main, censused 2026-12-25)

- `README.md` — carries the corpus table between `<!-- BeginTable -->` and
  `<!-- EndTable -->` (shelfmark, Gallica link, data/ folder, folios, form,
  century, pages, lines, genre, content). **ACCEPTED** as the manuscript
  table: read at parse time, never copied into code.
- `data/<manuscript folder>/` — 33 folders, one per manuscript; per page:
  - `<stem>.xml` — the ALTO v4 page as transcribed (138 files).
    **ACCEPTED**: the page grain; its lines are the passages.
  - `<stem>.chocomufin.xml` — the same page after the CI rewrote every
    character through `table.csv` (derived). **REJECTED** (skipped by
    rule; the sparse cone never fetches it); specimen committed.
  - `<stem>.jpg` — the page image (138 files). **REJECTED**
    (skipped by rule, never fetched); the test writes a stand-in.
- The manuscript (the folder) is the DOCUMENT grain; page and line are its
  citation levels.
- Repository root otherwise (htr-united.yml, CITATION.cff, table.csv, CI
  workflows, badges): not in the sparse cone, not read.

## Upstream's own count

htr-united.yml: 10769 lines over 138 files. The full tree through
the adapter (2026-12-25): 10769 TextLines, 339 empty →
10430 passages.

## Licence

The repository's htr-united.yml: `license: name: CC-BY 4.0, url:
https://creativecommons.org/licenses/by/4.0/`.

## Files

| path | why |
|---|---|
| `repo/README.md` | the repository README whole: the corpus table (33 folders, 35 rows) the adapter reads |
| `repo/data/bnf-arsenal-ms-3525/btv1b550008195_f180.xml` | Dit des trois Dames de Paris, 14th c. → fro; the first of two pages |
| `repo/data/bnf-arsenal-ms-3525/btv1b550008195_f182.xml` | its second page (page order, citations) |
| `repo/data/bnf-arsenal-ms-3350/btv1b10467112q_f19.xml` | a 15th-c. manuscript (→ frm) whose Content is "_" (no work named), with empty lines |
| `repo/data/bnf-arsenal-ms-3350/btv1b10467112q_f19.chocomufin.xml` | REJECTED specimen: the CI's character-table rewrite |
