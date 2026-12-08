# sks fixtures

Retrieved 2026-12-08.

- The repository: https://github.com/kb-dk/SKS_tei (default branch master,
  at commit 27a6b110c24e97b381e010595b50f3ca3d4ca8c9, 2023-03-09),
  shallow-cloned; files below as served at
  `https://raw.githubusercontent.com/kb-dk/SKS_tei/master/data/v1.9/<path>`.
  This directory mirrors the repository layout (`data/v1.9/<id>/<file>`).

Licence: the repository's LICENSE file is the CC0 1.0 Universal
dedication ("Creative Commons Legal Code / CC0 1.0 Universal"); GitHub's
licence field reads CC0-1.0. The TEI headers keep the print edition's
`<availability status="restricted"><p>copyright</p>` notice (Søren
Kierkegaard Forskningscenteret).

## Upstream's delivery grains

| grain | count | adapter |
|---|---|---|
| `data/v1.9/<id>/txt.xml` — the text ("Hovedtekst"): a work, a journal or notebook, a group of loose papers, a letter group, the dedications | 212 | TAKEN, one document each (211) |
| — `dok/txt.xml`, "Biografiske dokumenter": the editors' register of the biographical documents (descriptions and archive references; the documents are PDF facsimiles) | 1 | skipped by rule |
| `data/v1.9/<id>/kom.xml` — the editors' commentary ("Tekstkommentarer"), incl. `kort/kom.xml` (the maps) | 211 | skipped by rule (modern scholarship) |
| `data/v1.9/<id>/txr.xml` — the editors' textual account ("Tekstredegørelse") | 209 | skipped by rule (modern scholarship) |
| `data/v1.9/<id>/int_1.xml`, `int_2.xml` — the editors' introductions ("Indledning") | 13 | skipped by rule (modern scholarship) |
| `data/v1.9/<id>/capabilities.xml` — the directory's file manifest | 213 | skipped by rule |
| `data/v1.9/ATTIC/toc.xml` — the title table from sks.dk (XHTML: volume, page, short title, Danish and English titles, pseudonym, dates) | 1 | skipped by rule as a document; READ for the English titles, pseudonyms and dates |
| `data/v1.9/red/teidoc.xml` — the encoding documentation (a `<specs>` file) | 1 | skipped by rule |
| images (638 .jpg facsimiles, maps, vignettes), 17 PDFs, CSS/JS, DTDs, the `kort/` build scripts, `data/samplefile` (the bag's "Hello Bag!" placeholder) | — | never walked |
| repository root: README.md, LICENSE, the bagit manifests, `tei_allPlus.rnc`, `utilities/` (the editors' XSLT and batch scripts, incl. `rendition.xml`) | — | never walked |

## Files

- `data/v1.9/af/txt.xml` — WHOLE. *I Anledning af et anonymt Forslag til
  mig i dette Blads Nr. 79* (Fædrelandet, 7 April 1855): a published work
  with a header date, a head opening on its SKS page break, a table row, a
  `<choice>` abbr/expan and orig/reg.
- `data/v1.9/nb36/txt.xml` — TRIM. Journal NB36: the header whole; entries
  1 (the label: an apparatus lemma with a witness detail, a Papirer
  milestone), 6 (a struck variant in `<rdg>`) and 11 (abbreviations, an
  addition, manuscript page breaks, an SKS page break inside a paragraph,
  a marginal note with its reference marker); entries 2–5 and 7–10, 12–36
  cut.
- `data/v1.9/b70/txt.xml` — TRIM. Letters, "Familien Heiberg": the header
  with the correspDesc of letters 70 and 77 (the other seven cut), letter
  70 (from J.L. Heiberg to SK, 1836: three consecutive SKS page breaks, a
  closer with a table) and letter 77 (from SK to J.L. Heiberg, 1851, many
  struck variants); letters 71–76 and 78 cut.
- `data/v1.9/af/kom.xml` — TRIM. The commentary specimen: the titleStmt
  (closing tags kept from upstream) and one commentary note.
- `data/v1.9/af/txr.xml` — TRIM. The textual-account specimen: the
  titleStmt and the opening heads.
- `data/v1.9/af/capabilities.xml` — WHOLE. The manifest specimen.
- `data/v1.9/b1/int_1.xml` — TRIM. The introduction specimen (b1's other
  files not pinned): the titleStmt and the first head.
- `data/v1.9/dok/txt.xml` — TRIM. The biographical-documents register:
  the titleStmt and its first entry.
- `data/v1.9/ATTIC/toc.xml` — TRIM. The title table: the header row and
  the AF and NB36 rows.
- `data/v1.9/red/teidoc.xml` — TRIM. The encoding documentation: the
  declaration, the root and the colophon (`<kolofon>`).

## Cut recipe

Whole files were written from the shallow clone and byte-compared with
`cmp` (identical). Trims keep whole lines only, in upstream order (the
closing lines are upstream's own), and every trim was checked
well-formed and byte-compared with the line selection made from the clone.
One deviation: upstream's `red/teidoc.xml` has CRLF line ends; the trim
has LF (the file is never parsed, only skipped by its path).

## Reconciliation (whole-tree dry parse, 2026-12-08)

860 .xml under data/v1.9 = 211 documents + 649 skipped by rule (213
capabilities + 211 kom + 209 txr + 13 introductions + toc + teidoc +
dok/txt.xml), 0 unrecognized. Parse: 211 documents / 44,242 passages,
0 errors.
