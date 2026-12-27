# pmh fixtures

Retrieved 2026-12-26 from archive.org. Public domain: *Portugaliae
Monumenta Historica. Leges et Consuetudines*, vol. I (Olisipone: Typis
Academicis, 1856; Academia Real das Sciencias de Lisboa, ed. Alexandre
Herculano, died 1877). The item `portugaliaemonumentahistoricalegv1`
carries `licenseurl` http://creativecommons.org/publicdomain/mark/1.0/
(ARLIMA's upload of a Google scan).

## Delivery grains upstream serves

archive.org serves the series as ITEMS; each item carries the scan (a
text PDF), the OCR derivatives (hOCR HTML, chOCR, DjVu text, EPUB) and the
hOCR search-text + page-index pair. The adapter takes ONE whole-volume
item's hOCR pair as the document (page grain, the IaScanShelf family); the
scan files are never fetched (`ia_url` points at the scan).

The edition's own units — the laws, the forais (town charters) and the
customaries, each with a heading (Latin place name, Portuguese place name,
year) — are NOT taken as documents: the uncorrected OCR garbles the display
type of those headings (Viana reads "VIAM", Penela's year 1137 reads
"(139"), so a charter cut would misdate and merge charters. Page grain is
the unit the OCR keeps.

Item grains the census REJECTS, one real specimen each in `census/` (the
item's `/metadata/<identifier>` response, trimmed — see below), each
asserted to skip by `Pmh.census_verdict`:

- `census/portugaliaemonumentahistoricalegv2.json` — **no hOCR pair**:
  ARLIMA's Leges et Consuetudines vol. II (DjVu text only).
- `census/portugaliae-monumenta-historica-leges-vol-1-fasc-2.json` — a
  **folder upload**: Leges I fasc. 1, 2, 5, 6 and Leges II as five hOCR
  stems inside one item.
- **not the work** (title-query hits outside the Leges: Scriptores,
  Diplomata, Inquisitiones) — asserted on an inline metadata stub in the
  test.

And the accepted grain's own metadata:
`census/portugaliaemonumentahistoricalegv1.json` (eligible, adopted).

Specimen trim: the response's `metadata` block verbatim except the
operator fields (`uploader`, `curation`, `backup_location`), plus `files`
restricted to the PDF, DjVu-text and hOCR-pair entries
(`name`/`source`/`format`/`size` kept) and the original `files_count`.

## The hOCR pair (laid out as `canonical/pmh/` holds it)

`portugaliaemonumentahistoricalegv1/Portugaliae_monumenta_historica_Leg_V1_hocr_searchtext.txt.gz`
and `…_hocr_pageindex.json.gz`, from
`https://archive.org/download/portugaliaemonumentahistoricalegv1/<file name>`
(upstream: searchtext 1,613,961 B, sha256
1e82a484f2b7fa40897c045c7024e1f4ef328515ab1b91f42af981440774470b;
pageindex 12,606 B, sha256
698b78b1f880ce399afeee3b28c72f0f2bc758815f228341c17695659a4dc68b;
982 pages, 4,946,816 characters).

Trim recipe (a PAGE-SELECT cut, so the scan ordinals stay real): keep all
982 page-index rows; for the kept pages copy upstream's text slice
verbatim (character offsets, as the index counts them); every other page
becomes an empty span `[n, n]` — the shape a blank leaf has upstream. The
hOCR byte columns are kept as upstream has them. Kept pages (18,666
characters):

- 13 — the volume title page ("LEGES ET CONSVETVDINES VOLVMEN I");
- 365 — the section title of the forais ("CONSTITUTIONES CIVITATUM ET
  OPPIDORUM VULGO FORAES NUNCUPATAE");
- 382 — the first foral printed under a clean heading (Constantim de
  Panóias, 1096);
- 724, 725 — the Viana foral of Afonso III (heading "1258-1262", the
  editor's note on the two copies in the Livro I de Doações, and the text
  founding the town "in loco qui dicitur atrium in foce Limie").
