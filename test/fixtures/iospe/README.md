# IOSPE³ fixtures

- **Upstream:** https://github.com/kingsdigitallab/iospe (King's Digital Lab, King's College
  London; the IOSPE³ site, iospe.kcl.ac.uk — Ancient Inscriptions of the Northern Black Sea, third
  edition, with the Institute for the History of Material Culture, Russian Academy of Sciences),
  branch `main` at commit `e0d1215ffe9c16c342fe16fbbad74220a04840b5` (last commit 2026-11-18).
- **Retrieved:** 2026-12-28 (a blobless sparse clone of the inscription folder and the two place
  authority lists; every record censused).
- **Credit:** the IOSPE³ editors and translators named in each record's `titleStmt` (for example
  Irene Polinskaya, translator of 3.100 and 1.24), King's College London and the Institute for the
  History of Material Culture, St Petersburg.
- **Licence (repository root `LICENSE`, verbatim):**

  > MIT License
  >
  > Copyright (c) 2023 King's Digital Lab
  >
  > Permission is hereby granted, free of charge, to any person obtaining a copy
  > of this software and associated documentation files (the "Software"), to deal
  > in the Software without restriction, including without limitation the rights
  > to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
  > copies of the Software, and to permit persons to whom the Software is
  > furnished to do so, subject to the following conditions:
  >
  > The above copyright notice and this permission notice shall be included in all
  > copies or substantial portions of the Software.
  >
  > THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
  > IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
  > FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
  > AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
  > LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
  > OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
  > SOFTWARE.

  The records carry no availability statement of their own; the root licence is taken at face
  value (`license_class: attribution`). The files below are redistributed under it, with this
  notice and the credit above.
- **Layout:** mirrors the repository (`kiln/webapps/ROOT/…`), so `discover` scans this directory
  as-is.

## Delivery grains upstream serves (and which the adapter takes)

| Grain | Where | Taken? | Specimen here |
|---|---|---|---|
| Inscription record (one EpiDoc TEI file per inscription; volumes 1, 2.1, 3, 5) | `content/xml/tei/inscriptions/<vol>.<n>.xml` (1,605) | **TAKEN** — one document each, one passage per edition line | 1.24, 2.1.1.15, 3.100, 5.38 |
| Translation (`div[@type="translation"][@xml:lang]` > `p`, or > textpart `div` > `p`) | inside each record | **TAKEN** — the -en/-ru/-uk siblings | inside the four records |
| Shared header include (`encoding-desc.xml`, XIncluded by every record) | the inscription folder (its 1,606th file) | skipped by rule (`discovery_skips`) | `inscriptions/encoding-desc.xml` |
| Place authority lists (origin places → Pleiades; findspots → GeoNames + Pleiades) | `content/xml/tei/alists/origPlace.xml`, `findspot.xml` | **TAKEN INTO THE CONE** as lookup tables, never documents | both, trimmed |
| Bibliography (the `bib:` pointers' targets) | `content/xml/tei/alists/bibliography.xml` | rejected at the fetch (outside the cone) | trimmed to two entries |
| Indices and other authority lists (months, centuries, divine, persons, symbols…), `content/xml/tables` | `content/xml/tei/alists/`, `content/xml/tables/` | rejected at the fetch | `alists/months.xml` |
| Stylesheets (Kiln XSLT) | `kiln/webapps/ROOT/stylesheets/` | rejected at the fetch | `stylesheets/example-p5-xslt/teiheader.xsl` |
| Images | `content/images/` (site logos only); the inscription photographs are NOT in the repository — each record's `facsimile/graphic/@url` names an image on the site's image server | rejected (site furniture; no photograph to take) | the `<facsimile>` element inside each record |
| Site prose (corpus, landings, introductions), the Kiln/Solr/Cantaloupe application | `content/xml/tei/{corpus,landings,…}`, `kiln/` | rejected at the fetch | — |

## Files

| file | why this one |
|---|---|
| `3.100.xml` | The oath of the citizens of Chersonesos (IOSPE I² 401; volume 3), Greek, 57 lines, `lb break="no"`, a gap-only last line; Russian and English translations; origPlace p003 → Pleiades 226778, findspot sevastopol → GeoNames 694423; dated 350–268 BCE by palaeography. |
| `1.24.xml` | The Latin building inscription of Trajan's garrison at Tyras (volume 1), dated 114–117 CE; origPlace p061 → Pleiades 226800. |
| `2.1.1.15.xml` | A Berezan graffito (volume 2.1): the template's `notBefore="0001" notAfter="0001"` placeholder beside the editor's prose "IV century B.C.E."; origPlace p066 / findspot berezan, which have no authority entry upstream; English and Ukrainian translations, an empty Russian one. |
| `5.38.xml` | A Byzantine block (volume 5) with two textparts, two msParts each with its own summary and date, and translations nested in textpart divs. |

All four records and `encoding-desc.xml`, `months.xml`, `teiheader.xsl` are byte-identical whole
files; `origPlace.xml`, `findspot.xml` and `bibliography.xml` are trimmed to the entries named in
`manifest.yml`, header and nesting intact.
