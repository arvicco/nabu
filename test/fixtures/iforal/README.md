# iforal fixtures

Retrieved 2026-12-25 from https://github.com/Arch-W/iForal-Dataset (branch
`main`, commit b09f7c75, 2026-10-07), each file a whole, byte-identical copy
of `https://raw.githubusercontent.com/Arch-W/iForal-Dataset/main/<path>`, kept
under `repo/` (the adapter's workdir) so that upstream's README.md does not
collide with this one.

## Upstream's delivery grains (the tree at main, censused 2026-12-25)

- `README.md` — the dataset's description and its user warning (the lines
  were segmented and assigned mainly by a non-specialist). Fetched, quoted in
  the adapter; not parsed (no table in it).
- `data/foral_de_<place>[_<n>]_<year>/` — 67 folders, one per charter (the
  DOCUMENT grain; the folder name gives the place and the year):
  - `<n>.xml` — the PAGE 2019 page as transcribed (180 files). **ACCEPTED**:
    the page grain; its TextLines are the passages.
  - `<n>.jpg` / `<n>.jpeg` — the page image (178 + 2). **REJECTED** (skipped by
    rule, never fetched by the sparse cone); the test writes a stand-in.
- Nothing else in the tree.

## Upstream's own count

The dataset's record in the HTR-United catalogue
(github.com/HTR-United/htr-united, htr-united.yml, "iForal-Dataset"):
8,009 lines, 180 files, 183 regions. The full tree through the adapter
(2026-12-25): 67 documents, 180 pages, 8,009 TextLines, none empty → 8,009
passages.

## Licence

The repository states none. The HTR-United record: `license: name: CC-BY 4.0,
url: https://creativecommons.org/licenses/by/4.0/`.

## Files

| path | why |
|---|---|
| `repo/README.md` | the repository README whole |
| `repo/data/foral_de_vila_franca_1217/1.xml` | a Latin charter of 1217 (lat), with a later copy's rubric as its first line |
| `repo/data/foral_de_teloes_de_aguiar_2_1255/1.xml` | an Old Portuguese charter (roa-opt); an ordinal in the folder name |
| `repo/data/foral_de_guardao_1472/1.xml` | a Portuguese charter after 1400 (pt) |
