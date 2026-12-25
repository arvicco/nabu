# koenigsfelden fixtures

Retrieved 2026-12-25 from Zenodo record 5179361
(https://zenodo.org/records/5179361, doi:10.5281/zenodo.5179361, published
2021-08-11, version 1.0, licence field cc-by-4.0; "The textual data is
licensed under a CC-BY 4.0 International license"). Each file is a whole,
byte-identical member of one of the record's zips, at its path inside the
zip under the subdirectory the adapter fetches that zip into (the zip's
single top directory removed, as `ZipFetch` unpacks it):

| subdirectory | zip (files API: `https://zenodo.org/api/records/5179361/files/<zip>/content`) | bytes | members |
|---|---|---|---|
| `kbs/` | `kbs_pageXML.zip` (top `kbs/` removed) | 8,264,842 | 946 |
| `u17/` | `u17_pageXML.zip` (top `exports/` removed) | 21,207,954 | 9,642 |
| `tei/` | `all_teis.zip` (two tops, kept) | 19,030,130 | 3,104 |

## Upstream's delivery grains (the record and the three zips, read 2026-12-25)

- `<zip>/export_job_<n>/<Transkribus docId>/<folder>/page/<stem>.xml` — the
  Transkribus PAGE 2013 export of one page (one side of a charter: `_r`,
  `_v`, `_s01` …; one leaf side of a cartulary: `saa-0428_122v`). 3,010 in
  `u17`, 924 in `kbs`. **ACCEPTED**: the page grain; its TextLines are the
  passages. The DOCUMENT grain is the folder — a single-sheet charter
  (`u-17_0778`; `u-17_0023_01`/`_02` are two engrossments, each with its own
  TEI) or a cartulary (`AA_0428`, `AA_0428a`, `AA_0429`).
- `<folder>/metadata.xml` — the Transkribus document record (1,315 + 3).
  **READ, skipped by rule**. Specimens: `u17/…/u-17_0002/metadata.xml`,
  `kbs/…/AA_0428/metadata.xml` (its created range dates AA/0428).
- `<folder>/mets.xml` — the export's METS page list (1,315 + 3). **Skipped
  by rule** (pages go in natural order of their stems). Specimen:
  `u17/…/u-17_0002/mets.xml`.
- `export_job_<n>/log.txt` — the export log (28 + 3). **Skipped by rule**.
  Specimens: `u17/export_job_2001798/log.txt`, `kbs/export_job_2002126/log.txt`.
- `all_teis/<name>.xml` — the edition's TEI per charter (`U-17_*`, 1,096)
  and per cartulary copy (`AA_*`, 455). **READ, skipped by rule**: the
  charter's origDate, origPlace, textLang, shelfmark, summary and keywords;
  a copy's `pb/@source` + `@facs` line references into the cartulary pages.
  Its edited text is not ingested.
- `__MACOSX/all_teis/._<name>.xml` — AppleDouble forks (1,552). **REJECTED**
  (archive debris). Specimen: `tei/__MACOSX/all_teis/._U-17_0002.xml`.
- REJECTED folders, by rule, with a specimen each:
  - `TRAINING_TESTSET_Fricker_M3+` — a recognition test set, not a charter:
    `u17/export_job_2001821/115041/TRAINING_TESTSET_Fricker_M3+/metadata.xml`;
  - a second export of one Transkribus document (the same docId in two
    jobs; the first job kept): `u17/export_job_2001833/36936/u-17_0409/page/U-17_0409_r.xml`;
  - an older Transkribus document of the same charter (the docId whose
    pages were edited last is kept): `u17/export_job_2001833/37077/u-17_0409/page/U-17_0409_r.xml`
    (2018, empty lines; 36936 of 2021 kept);
  - a charter folder with no TEI file (64 — no date or language stated):
    `u17/export_job_2001814/25395/u-17_0679/page/U-17_0679_v.xml`.
- `digitized_documents.zip` (21,002,456,080 bytes) — the images. **REJECTED**,
  never fetched; no specimen.

## Files kept as documents

| document | pages | why |
|---|---|---|
| `aa-0428` | `122v` | the dated cartulary (1335–1336): 47 German lines, all cited by the copy `AA_0428_0102a` → gmh |
| `aa-0428a` | `032` | an undated cartulary: 20 lines, two copies (`AA_0428a_0461`, `AA_0428a_L_0032`) and uncited paratext → de |
| `u-17-0002` | r, v | Latin, 24 March 1291, issued at Säckingen: 45 lines |
| `u-17-0009` | r, v | German, 25 April 1310, Baden → gmh: 32 lines |
| `u-17-0409` | r, v | German, 1387, three exports (the rejected ones above): 41 lines |
| `u-17-0778` | r, v | German, 1476, "o.O." (no place) → de: 32 lines |

## Reconciliation (the deposit's own figures)

The HTR-United catalogue: about 60,000 lines. Census of the zips: non-empty
TextLines 48,940 in the charters (one export per charter) + 10,526 in the
cartularies = 59,466; the adapter yields 59,463 over 1,099 documents. The
cartularies carry 27,957 TextLines, 17,431 of them empty in PAGE (those
copies' text is in the TEI only).

Re-cut: fetch the zip and copy the member at the path shown (the `u17`
names lose `exports/`, the `kbs` names `kbs/`).
