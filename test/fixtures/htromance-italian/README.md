# htromance-italian fixtures

Retrieved 2026-12-25 from https://github.com/HTRomance-Project/medieval-italian
(branch `main`, last push 2025-01-22), each file a whole, byte-identical
copy of `https://raw.githubusercontent.com/HTRomance-Project/medieval-italian/main/<path>`, kept under `repo/` (the adapter's workdir) so
that upstream's own README.md does not collide with this one.

## Upstream's delivery grains (the tree at main, censused 2026-12-25)

- `README.md` — carries the corpus table between `<!-- BeginTable -->` and
  `<!-- EndTable -->` (shelfmark, Gallica link, data/ folder, folios, form,
  century, pages, lines, genre, content). **ACCEPTED** as the manuscript
  table: read at parse time, never copied into code.
- `data/<manuscript folder>/` — 11 folders, one per manuscript; per page:
  - `<stem>.xml` — the ALTO v4 page as transcribed (61 files).
    **ACCEPTED**: the page grain; its lines are the passages.
  - `<stem>.chocomufin.xml` — the same page after the CI rewrote every
    character through `table.csv` (derived). **REJECTED** (skipped by
    rule; the sparse cone never fetches it); specimen committed.
  - `<stem>.jpg` — the page image (61 files). **REJECTED**
    (skipped by rule, never fetched); the test writes a stand-in.
- The manuscript (the folder) is the DOCUMENT grain; page and line are its
  citation levels.
- Repository root otherwise (htr-united.yml, CITATION.cff, table.csv, CI
  workflows, badges): not in the sparse cone, not read.

## Upstream's own count

htr-united.yml: 2956 lines over 61 files. The full tree through
the adapter (2026-12-25): 2956 TextLines, 0 empty →
2956 passages.

## Licence

The repository's htr-united.yml: `license: name: CC-BY 4.0, url:
https://creativecommons.org/licenses/by/4.0/`.

## Files

| path | why |
|---|---|
| `repo/README.md` | the repository README whole: the corpus table (11 folders) |
| `repo/data/bnf-it-912/btv1b52501692k_f14.xml` | Venetian price lists, 14th c. → vec |
| `repo/data/bnf-it-912/btv1b52501692k_f14.chocomufin.xml` | REJECTED specimen: the CI's character-table rewrite |
| `repo/data/bnf-it-1534/btv1b52504356m_f106.xml` | G. B. Strozzi, Rime, 16th c. → it; a NumberingZone line first |
