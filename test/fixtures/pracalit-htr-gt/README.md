# pracalit-htr-gt fixtures

Retrieved 2026-12-27 from Zenodo record 6967421 ("OCR model for Pracalit for
Sanskrit and Newar MSS 16th to 19th C., Ground Truth", Alexander O'Neill,
SOAS University of London, 2022-08-05; licence field `cc-by-4.0`):

    https://zenodo.org/api/records/6967421/files/export_job_3435367.zip/content
    (503,947,549 B, md5 76d464a6b656482b7c0594c0cb37fb18 — the record's own)

The record's description, read first-hand: transcripts "into Pracalit
Unicode of four Nepalese manuscripts … Hitopadeśa (MIK I 4851) (mixed Newar
and Sanskrit dating to 1561) and Vetālapañcaviṃśati (HS. Or. 6414) (Newar
dating to 1675) as well as … Avalokiteśvaraguṇakāraṇḍavyūha (MS Add. 1322)
(Sanskrit, 18th century) and … Madhyamasvayaṃbhūpurāṇa (RAS Hodgson MS 23)
(Newar and Sanskrit dating to c. 1800)", "training … on 441 pages".

## Delivery grains upstream serves

The record holds one file, the zip: a Transkribus export of document
1097629, 1,784 members (censused from its central directory, read by one
range request):

- `…/page/MS B Vetala 6414-<NNNN>.xml` (213): PAGE 2013 XML of the Vetāla's
  page images 0008–0221. ACCEPTED: the manuscript is the document, each page
  a passage.
- `…/page/` XML of the other three manuscripts (228: Hitopadeśa 29,
  Madhyamasvayaṃbhūpurāṇa 102, Kāraṇḍavyūha `p<NNN>.xml` 97): skipped by
  rule (`other_manuscript`). Two mix Newar and Sanskrit line by line with no
  language mark, the third is Sanskrit.
- The page images, `.jpg`/`.png` (441): skipped by rule (`page_image`).
- `metadata.xml`, `mets.xml`: Transkribus document records, skipped by rule.
- `log.txt`, `.DS_Store` files and the `__MACOSX/` resource forks of every
  member (896 together): archive furniture, skipped by rule.
- Directory entries (4): ignored.

## The trim

`export_job_3435367.zip` here is a verbatim-member trim of the real zip:
each member's local header, name, extra field and compressed data copied
byte for byte from range requests, the central directory rebuilt. Kept (9):

- `…/page/MS B Vetala 6414-0010.xml`, `…-0011.xml`: the accepted grain, six
  lines each.
- `…/page/Hitopadesa Berlin 01-0002.xml`: an `other_manuscript` specimen.
- `…/MS B Vetala 6414-0221.jpg` (54 KB, the smallest image): `page_image`.
- `…/metadata.xml`: `document_record`.
- `export_job_3435367/log.txt`, `…/.DS_Store`,
  `__MACOSX/…/page/._MS B Vetala 6414-0010.xml`: `archive_furniture`.
- `…/page/`: a directory entry.

(`…` = `export_job_3435367/1097629/Copy_of_HTR_Train_Set_'Pracalit_for_Sanskrit_and_Newar_MSS_16th_to_19th_C_'`.)

Re-cut recipe: read the zip's central directory (the last 600,000 bytes),
then fetch each member above by a range request from its local-header
offset, at least 10 s apart, and write the members raw with a rebuilt
central directory. Never unzip and re-zip.
