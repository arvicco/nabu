# htromance-latin fixtures

Retrieved 2026-12-25 from https://github.com/HTRomance-Project/medieval-latin
(branch `main`, last push 2025-01-22), each file a whole, byte-identical
copy of `https://raw.githubusercontent.com/HTRomance-Project/medieval-latin/main/<path>`, kept under `repo/` (the adapter's workdir) so
that upstream's own README.md does not collide with this one.

## Upstream's delivery grains (the tree at main, censused 2026-12-25)

- `README.md` — carries the corpus table between `<!-- BeginTable -->` and
  `<!-- EndTable -->` (shelfmark, Gallica link, data/ folder, folios, form,
  century, pages, lines, genre, content). **ACCEPTED** as the manuscript
  table: read at parse time, never copied into code.
- `data/<manuscript folder>/` — 27 folders, one per manuscript; per page:
  - `<stem>.xml` — the ALTO v4 page as transcribed (143 files).
    **ACCEPTED**: the page grain; its lines are the passages.
  - `<stem>.chocomufin.xml` — the same page after the CI rewrote every
    character through `table.csv` (derived). **REJECTED** (skipped by
    rule; the sparse cone never fetches it); specimen committed.
  - `<stem>.jpg` — the page image (146 files). **REJECTED**
    (skipped by rule, never fetched); the test writes a stand-in.
  - a layout-only page: an ALTO file whose every line's CONTENT is empty
      (BnF lat. 6337 carries three, `_f9`–`_f11`, beside its transcribed
      `-f9`–`-f13`). **REJECTED** (skipped by rule); specimen committed.
- The manuscript (the folder) is the DOCUMENT grain; page and line are its
  citation levels.
- Repository root otherwise (htr-united.yml, CITATION.cff, table.csv, CI
  workflows, badges): not in the sparse cone, not read.

## Upstream's own count

htr-united.yml: 9008 lines over 143 files. The full tree through
the adapter (2026-12-25): 9008 TextLines, 196 empty →
8812 passages.

## Licence

The repository's htr-united.yml: `license: name: CC-BY 4.0, url:
https://creativecommons.org/licenses/by/4.0/`.

## Files

| path | why |
|---|---|
| `repo/README.md` | the repository README whole: the corpus table (27 folders, 28 rows) |
| `repo/data/bnf-lat-13388/btv1b105423611-f20.xml` | the 9th-c. codex BnF lat. 13388, first of two pages |
| `repo/data/bnf-lat-13388/btv1b105423611-f21.xml` | its second page |
| `repo/data/bnf-lat-13388/btv1b105423611-f21.chocomufin.xml` | REJECTED specimen: the CI's character-table rewrite |
| `repo/data/bnf-smith-lesouëf-12/btv1b525133052-f7.xml` | a folder name with a diacritic (folded to bnf-smith-lesouef-12); DropCapitalZone lines |
| `repo/data/bnf-lat-6337/btv1b8452769g_f9.xml` | REJECTED specimen: a layout-only page (every line's CONTENT empty) beside its transcribed twin btv1b8452769g-f9.xml |
