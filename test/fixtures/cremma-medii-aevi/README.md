# cremma-medii-aevi fixtures

Retrieved 2026-12-25 from https://github.com/HTR-United/CREMMA-Medieval-LAT
(branch `main`, commit 29252596, 2024-07-12), each file a whole,
byte-identical copy of
`https://raw.githubusercontent.com/HTR-United/CREMMA-Medieval-LAT/main/<path>`,
kept under `repo/` (the adapter's workdir).

## Upstream's delivery grains (the tree at main, censused 2026-12-25)

- `data-registry.csv` — one row per manuscript (shelfmark, folder,
  notBefore/notAfter, type, script, content, scribe, origin and its source).
  **READ** as the manuscript table.
- `data/<folder>/` — 21 folders, one per manuscript (the DOCUMENT grain); per
  page:
  - `<stem>.xml` — the ALTO v4 page as transcribed (121). **ACCEPTED**, except:
  - a layout-only page — every line's CONTENT empty (Laur. Plut. 53.09, view
    0397). **REJECTED** (skipped by rule); specimen committed.
  - `<stem>.chocomufin.xml` — the CI's character-table rewrite (121, derived).
    **REJECTED** (skipped by rule; not in the cone); specimen committed.
  - `<stem>.txt` — a derived plain-text copy (121). **REJECTED** (skipped by
    rule; not in the cone); the test writes a stand-in.
  - `<stem>.jpg` / `.jpeg` — the page image (122). **REJECTED**; the test
    writes a stand-in.
- Repository root otherwise (README.md with its line table, htr-united.yml,
  table.csv, the datapaper and its images, the keyboard, a font): not in the
  cone, not read.

## Upstream's own count

README line table and htr-united.yml: 7,274 lines over 121 files. The full
tree through the adapter (2026-12-25): 21 documents, 120 pages (1 layout-only
skipped), 7,274 TextLines, 463 empty (partly transcribed pages and the
layout-only page's 32) → 6,811 passages.

## Licence

htr-united.yml: `license: - name: CC-BY 4.0, url:
https://creativecommons.org/licenses/by/4.0/`. No LICENSE file.

## Files

| path | why |
|---|---|
| `repo/data-registry.csv` | the manuscript table whole (21 rows) |
| `repo/data/Egerton821/54v.xml` | London, BL, Egerton 821, 12th c., origin Southern France |
| `repo/data/Egerton821/54v.chocomufin.xml` | REJECTED specimen: the CI's character-table rewrite |
| `repo/data/LaurentianusPluteus53.09/Plut._53.09_0394.xml` | a transcribed page of Laur. Plut. 53.09 (origin "Not found") |
| `repo/data/LaurentianusPluteus53.09/Plut._53.09_0397.xml` | REJECTED specimen: a layout-only page |
