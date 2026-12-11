# oic-htr fixture

Retrieved 2026-12-11 from the author's GitHub repository
https://github.com/NKCZ/oicen-corpus-parchment-1150-1450, tag `v0.1`
(commit `2874bf08a7d2ebd0f661556c5321203847864155`; the same release is
deposited as doi:10.5281/zenodo.24891727 — Zenodo was not contacted):

- `TextLinesData/textlines.csv` — the Git LFS payload, via
  https://media.githubusercontent.com/media/NKCZ/oicen-corpus-parchment-1150-1450/2874bf08a7d2ebd0f661556c5321203847864155/TextLinesData/textlines.csv
  (297,347,826 bytes; sha256 `9399cd15…25ec1` = the LFS pointer's own oid;
  CRLF line ends; 1,259,635 rows, 373 manuscript folders, 25,792 pages).
- `manuscripts_before_1450.csv` — via
  https://raw.githubusercontent.com/NKCZ/oicen-corpus-parchment-1150-1450/2874bf08a7d2ebd0f661556c5321203847864155/manuscripts_before_1450.csv
  (121,354 bytes, sha256 `28f9c8c7…57d4aa`, 470 ONP rows). The adapter
  lands it under `catalog/`.

Licence: README "License" — "The license of the corpus is CC BY-SA 4.0";
the fixture is a redistribution of CC BY-SA material, credited.

## Delivery grains (every grain the release serves)

| grain | where | taken? |
|---|---|---|
| PAGE XML page | `<Handrit\|Sprogsamlinger\|Holm>/<shelfmark>/oicen_catmus/<page>.xml` — 374 folders in the tree (255 / 87 / 32), ~170–900 KB each (glyph + word coordinates): the bulk of the ~2.6 GB release; no images are distributed | REJECTED — the same text as the line table; never fetched. One page pinned, trimmed to its first region / line / three words: `Handrit/AM 325 XI 2 o 4to/oicen_catmus/AM04-0325-XI-2-o-0001r.xml`; discovery_skips counts it by rule |
| line table | `TextLinesData/textlines.csv` | TAKEN — the text layer |
| line-table twins | `TextLinesData/textlines.xlsx`, `textlines.parquet` (LFS) | REJECTED — the same rows; the parquet LFS pointer (134 bytes, as git serves it) is pinned and counted by rule |
| manuscript folder | `manuscript_folder` column | TAKEN — the DOCUMENT |
| page | `page_id` column (the image file name) | TAKEN — the PASSAGE, lines joined by newline |
| text line | one row | inside the passage (its `conf` → `line_conf`) |
| ONP manuscript list | `manuscripts_before_1450.csv` | TAKEN as the metadata join; rows with no folder are never documents |
| notebooks, scripts | `1.ExtractLines.ipynb`, `2.ExtractGlyphs.ipynb`, `htr.py`, `segment.py`, `manuscripts_before_1450.xlsx` | REJECTED — tooling / a twin; never fetched |

Reconciliation: README table 375 folders / 25,903 images; the tag's tree
374 folders; the line table 373 folders / 25,792 pages / 1,259,635 lines
(exactly the README's post-filter line count). The folder the table lacks
is AM 325 I 4to (36 PAGE XML pages in the tree, no rows).

## The cuts

`TextLinesData/textlines.csv`: the header plus rows copied byte-verbatim
(CRLF kept), in upstream order:

- `AM 173 d A 10, 13 4to` (Handrit) — pages 1r, 1v, first 6 lines each; the
  folder name is a quoted CSV field; joins two ONP rows through the
  Handrit idno.
- `AM 325 XI 2 o 4to` (Handrit) — whole (2 pages, 26 lines); exact name join.
- `Holm perg 7 4to` (manuscripta.se) — pages f. 10r, f. 1r, f. 1v, f. 2r
  (upstream's string order), first 4 lines each; natural order puts
  f. 10r last.
- `AM 233 IV 8o` (Sprogsamlinger) — whole (2 pages, 39 lines); joins the
  two ONP part rows (AM 233 IV 1 8°, AM 233 IV e 8°) by the parts rule.
- `AM 315 e-f fol` (Sprogsamlinger) — first 2 pages, first 5 lines each;
  joins no ONP row.

`catalog/manuscripts_before_1450.csv`: the header plus the rows the cuts
join (AM 173 d A 10 / 13 4to, AM 233 IV 1 / e 8°, AM 325 XI 2 o 4to,
Holm perg 7 4to) and two with no text in the table — AM 132 fol
(Möðruvallabók, left out upstream: a Menota edition exists) and AM 325 I
4to (in the tree, absent from the table).
