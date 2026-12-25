# ciham-fabliaux fixtures

Retrieved 2026-12-25 from https://github.com/CIHAM-HTR/Fabliaux (branch
`master`, commit 8df34b4, last push 2026-01-12), each file a whole,
byte-identical copy of `https://raw.githubusercontent.com/CIHAM-HTR/Fabliaux/master/<path>`,
kept under `repo/` (the adapter's workdir) so that upstream's own README.md
does not collide with this one.

## Upstream's delivery grains (the tree at master, censused 2026-12-25)

- `README.md` — the project's description, its licence statement
  ("License : CC-BY 4.0") and a Data List table of five rows (shelfmark,
  Biblissima link, pages, type, century, colour, content). The rows name
  no data/ folder, so the adapter carries the table per folder in code; the
  file is fetched for reference.
- `data/<manuscript folder>/` — 5 folders (bern_354, bnf_Mazzarine_1553,
  bnf_fr_1593, bnf_fr_25545, bnf_fr_837), one per manuscript; per page:
  - `<stem>.mufichecker.xml` — the ALTO v4 page as transcribed (25 files).
    **ACCEPTED**: the page grain; its lines are the passages.
  - `<stem>.jpg` / `.jpeg` — the page image (25 files). **REJECTED**
    (skipped by rule, never fetched); the CIHAM-HTR Liber test writes the
    stand-in for the shared class.
  - No `.chocomufin.xml` copies in this repository.
- The manuscript (the folder) is the DOCUMENT grain; page and line are its
  citation levels.
- Repository root otherwise (htr-united.yml, CITATION.cff, table.csv,
  badges, CI workflows): not in the sparse cone, not read.

## Upstream's own count

htr-united.yml: 2070 lines over 25 files. The full tree through the
adapter (2026-12-25): 25 pages, 2070 TextLines, none empty → 2070
passages in 5 documents.

## Licence

README.md "## License : CC-BY 4.0"; htr-united.yml `license: - name:
CC-BY 4.0, url: https://creativecommons.org/licenses/by/4.0/`;
CITATION.cff `license: CC-BY-4.0`. No LICENSE file.

## Files

| path | why |
|---|---|
| `repo/README.md` | the repository README whole: the Data List and the licence |
| `repo/data/bnf_fr_837/Recueil_de_fabliaux_dits_contes_[...]Hugues_Piaucelle_btv1b55013464t_142.mufichecker.xml` | BnF fr. 837 (13th c.), Trois dames qui troverent un vit |
| `repo/data/bern_354/e-codices_bbb-0354_146v_max.mufichecker.xml` | Bern 354 (14th c.), Berangier au long cul: a manuscript held outside Paris |
