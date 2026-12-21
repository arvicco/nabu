# Geste fixtures

- **Upstream:** the git repository `github.com/Jean-Baptiste-Camps/Geste` — "Geste: un corpus de
  chansons de geste", dir. Jean-Baptiste Camps, with Elena Albarran, Alice Cochet & Lucence Ing,
  Paris, 2016– (Zenodo concept DOI 10.5281/zenodo.1744918; the v02 release is Zenodo 2630574,
  2019-04-05). Default branch `master`, HEAD `71737a20632383cd5c88d9547ba15ea8feb1f641`
  (committed 2021-08-30).
- **Retrieved:** 2026-12-21, raw files from
  `https://raw.githubusercontent.com/Jean-Baptiste-Camps/Geste/master/<path>`; the tree listing and
  every TEI header (first 40 KB of each of the 34 files) were read for the census below.
- **Licence:** the repository README, verbatim: "Les textes médiévaux sont du domaine public."
  (Public Domain Mark 1.0: "Medieval texts are free of known copyright restrictions.") and "Le reste
  est mis à disposition selon une licence Creative Commons Attribution - Partage dans les Mêmes
  Conditions 4.0 International (CC BY-SA 4.0)."; every file's `<availability>` carries the same two
  `<licence>`s. → `license_class: attribution`. Redistributed here under CC BY-SA 4.0, with this
  attribution.
- **Layout:** mirrors the repository tree (the adapter's workdir is the clone), so `discover` scans
  this directory as-is. This README stands where upstream's README.md stands.

## Delivery grains in the repository — and which the adapter takes

| Grain | Where | Taken? |
|---|---|---|
| TEI P5 text with reviewed linguistic annotation (`ed_` = a digitized edition, `transcr_` = a fresh manuscript transcription) | `xml_gold/*.xml` (26) | **TAKEN** — one document each, one passage per `<l>`; tokens index gold |
| TEI P5 text with unreviewed annotation | `xml_silver/*.xml` (8) | **TAKEN** (7) — passages with lemmas declare silver; the files read carry `@lemma=""` or none |
| An earlier unnumbered working copy of the Guessard Otinel (root xml:id `ed_OtinG`, as in its successor) | `xml_silver/ed_OtinG.xml` | **REJECTED by rule** while `ed_OtinG_pos.xml` (the same edition, numbered and tokenized) is present; specimen pinned |
| Working documents, the sources of the gold transcriptions | `xml_src/*.xml` (6) | **REJECTED by rule**; specimen `transcr_Fier_V.xml` |
| The annotated texts as TSV | `tsv/*.tsv` (26) | **REJECTED by rule**; specimen `ed_GarLorrBe2.tsv` |
| Plain-text exports | `txt/abbr-graphem`, `txt/allogr`, `txt/norm`, `txt/token` (51 `.txt`) | **REJECTED by rule**; specimen `txt/norm/ed_GarLorrBe2_pos.txt` |
| The model, entity DTD, stylesheets, transformations, annotation docs | `odd/`, `dtd/`, `css/`, `xsl/`, `doc/` | not a text grain — not counted; `dtd/abreviations.dtd` pinned because the transcriptions load it |

Upstream's own count: README names the three canonical folders (gold, silver, src) and gives no
totals; the Zenodo record lists only release notes. Reconciliation: 26 + 8 TEI files in the two
taken folders = 33 documents + 1 superseded copy.

## Files

| file | why this one |
|---|---|
| `xml_gold/ed_GarLorrBe2.xml` | Whole. A gold digitized edition (Bertoni's Berne 113 extracts of Garin le Lorrain): `<w lemma pos msd>` on every word, `<ex>` expansions, `<choice><abbr><expan>`, `rend="elision"` without an apostrophe in the bytes, `rend="aggl"`, an Italian `<front>`, typed composition/manuscript dates, Jonas 5643. |
| `xml_gold/transcr_GarLorr_X.xml` | Whole. A gold allographetic transcription of the same poem (Vat. lat. 273): a DOCTYPE loading `../dtd/abreviations.dtd` plus an internal subset, letters written as entities, `<pc type="orig">` and `<pc type="supplied">`, `<q>`, no `<langUsage>`. The work-registry pair with the file above. |
| `xml_silver/ed_CroisBaudriM2.xml` | Whole. A silver edition (Meyer's Hatton fragments of the Siège d'Antioche): `<w>` without lemmas, a standalone `<abbr>`, supplied quotes, `<note>`s inside lines, declared language xno. |
| `xml_silver/ed_OtinG_pos.xml` | Trimmed: the header, then `<text>` with the `<front>` cut and the `<body>` through laisse I (its `<app>`: 19 base lines in `<lem wit="#a">`, the 12-line Anglo-Norman opening of ms b in `<rdg wit="#b">`, the editors' note). `lemma=""`/`type=""` on every word, `<num>`, supplied apostrophes, an untyped `<creation>` date, three ranked languages. |
| `xml_silver/ed_OtinG.xml` | Trimmed the same way (header, body through laisse I). Rejected grain specimen. |
| `xml_src/transcr_Fier_V.xml` | Trimmed: the header and the first laisse. Rejected grain specimen. |
| `tsv/ed_GarLorrBe2.tsv`, `txt/norm/ed_GarLorrBe2_pos.txt` | Whole. Rejected grain specimens. |
| `dtd/abreviations.dtd` | Whole. The entity declarations the transcriptions load. |

Untrimmed files are byte-identical copies of upstream's.
