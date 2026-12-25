# htromance-spain fixtures

Retrieved 2026-12-25 from https://github.com/HTRomance-Project/middle-ages-in-spain
(branch `main`, last push 2025-01-22), each file a whole, byte-identical
copy of `https://raw.githubusercontent.com/HTRomance-Project/middle-ages-in-spain/main/<path>`, kept under `repo/` (the adapter's workdir) so
that upstream's own README.md does not collide with this one.

## Upstream's delivery grains (the tree at main, censused 2026-12-25)

- `README.md` — carries the corpus table between `<!-- BeginTable -->` and
  `<!-- EndTable -->` (shelfmark, Gallica link, data/ folder, folios, form,
  century, pages, lines, genre, content). **ACCEPTED** as the manuscript
  table: read at parse time, never copied into code.
- `data/<manuscript folder>/` — 15 folders, one per manuscript; per page:
  - `<stem>.xml` — the ALTO v4 page as transcribed (86 files).
    **ACCEPTED**: the page grain; its lines are the passages.
  - `<stem>.chocomufin.xml` — the same page after the CI rewrote every
    character through `table.csv` (derived). **REJECTED** (skipped by
    rule; the sparse cone never fetches it); specimen committed.
  - `<stem>.jpg` — the page image (86 files). **REJECTED**
    (skipped by rule, never fetched); the test writes a stand-in.
- The manuscript (the folder) is the DOCUMENT grain; page and line are its
  citation levels.
- Repository root otherwise (htr-united.yml, CITATION.cff, table.csv, CI
  workflows, badges): not in the sparse cone, not read.

## Upstream's own count

htr-united.yml: 4504 lines over 86 files. The full tree through
the adapter (2026-12-25): 4504 TextLines, 5 empty →
4499 passages.

## Licence

The repository's htr-united.yml: `license: name: CC-BY 4.0, url:
https://creativecommons.org/licenses/by/4.0/`.

## Files

| path | why |
|---|---|
| `repo/README.md` | the repository README whole: the corpus table (15 folders) |
| `repo/data/bnf-esp-229/laberinto_4r.xml` | Juan de Mena, Laberinto de Fortuna, 15th c. → osp |
| `repo/data/bnf-esp-229/laberinto_4r.chocomufin.xml` | REJECTED specimen: the CI's character-table rewrite |
| `repo/data/bnf-esp-368/dialogos_grado_perfecion_v5.xml` | a 16th-c. Castilian copy → es; a free-named page stem |
