# ciham-liber fixtures

Retrieved 2026-12-25 from https://github.com/CIHAM-HTR/Liber (branch
`main`, commit c4d4d3e, last push 2023-10-04), each file a whole,
byte-identical copy of `https://raw.githubusercontent.com/CIHAM-HTR/Liber/main/<path>`,
kept under `repo/` (the adapter's workdir) so that upstream's own README.md
does not collide with this one.

## Upstream's delivery grains (the tree at main, censused 2026-12-25)

- `README.md` — the project's description, its licence statement
  ("License : CC-BY 4.0") and a Data List table of three rows (shelfmark,
  Biblissima link, pages, century, language, colour, content,
  transcriber). The rows name no data/ folder, so the adapter carries the
  table per folder in code; the file is fetched for reference.
- `data/<manuscript folder>/` — 4 folders (BnF_Naf_27401, BnF_fr_263,
  Lisboa_bibl_nac_134, Lisboa_bibl_nac_135), one per manuscript volume; per
  page:
  - `<stem>.mufichecker.xml` — the ALTO v4 page as transcribed (37 files).
    **ACCEPTED**: the page grain; its lines are the passages.
  - `<stem>.mufichecker.chocomufin.xml` — the same page after the CI's
    rewrite through `table.csv` (derived; at this commit byte-equal to its
    source). **REJECTED** (skipped by rule; the sparse cone never fetches
    it); specimen committed.
  - `<stem>.jpg` / `.jpeg` — the page image (37 files). **REJECTED**
    (skipped by rule, never fetched); the test writes a stand-in.
  - `.DS_Store` in two folders — not fetched (outside the sparse cone);
    would count as unrecognized.
- The manuscript volume (the folder) is the DOCUMENT grain; page and line
  are its citation levels.
- Repository root otherwise (htr-united.yml, CITATION.cff, LICENSE,
  table.csv, badges, CI workflows): not in the sparse cone, not read.

## Upstream's own count

htr-united.yml: 3789 lines over 37 files. The full tree through the
adapter (2026-12-25): 37 pages, 3789 TextLines, 1 empty → 3788 passages
in 4 documents.

## Licence

README.md "## License : CC-BY 4.0"; htr-united.yml `license: - name:
CC-BY 4.0, url: https://creativecommons.org/licenses/by/4.0/`;
CITATION.cff `license: CC-BY-4.0`. The repository's LICENSE file is the MIT
licence for "the Software".

## Files

| path | why |
|---|---|
| `repo/README.md` | the repository README whole: the Data List and the licence |
| `repo/data/BnF_fr_263/198r.mufichecker.xml` | BnF fr. 263 (Bersuire, 15th c.), first page; blocks without SegmOnto tags |
| `repo/data/BnF_fr_263/198v.mufichecker.xml` | its second page |
| `repo/data/BnF_fr_263/198r.mufichecker.chocomufin.xml` | REJECTED specimen: the CI's character-table rewrite |
| `repo/data/Lisboa_bibl_nac_135/021-Trevet Lisboa 2 483.mufichecker.xml` | a Lisbon volume of Trevet (Latin); a page name with spaces; the set's one empty line |
