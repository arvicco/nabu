# USEP fixtures

- **Upstream:** https://github.com/Brown-University-Library/usep-data (the U.S. Epigraphy
  Project, Brown University Library; site library.brown.edu/projects/usep), branch `master` at
  commit `e2012c21330a509618daf21b9f68919f506f8714`.
- **Retrieved:** 2026-11-29 (a full shallow clone, every record censused).
- **Licence:** the project site's footer, verbatim: "This work is licensed under a Creative
  Commons Attribution-NonCommercial-ShareAlike 4.0 International License" (read 2026-11-29) →
  `license_class: nc`. The records carry no statement of their own except 11 Columbia University
  records ("This work is licensed under the Creative Commons Attribution 3.0 Unported, License"),
  which take license_override `attribution` (`NY.NY.CU.Butl.L.39` below). Placement: the public
  `test/fixtures/` tree — CC BY-NC-SA permits redistribution with attribution under the same
  terms (the ottoman-ocr precedent for nc sources; only non-redistributable samples go to
  `local/fixtures/`). These six files are redistributed whole under those terms, with this
  attribution.
- **Layout:** mirrors the repository (`xml_inscriptions/`), the sparse cone.

## Delivery grains upstream serves (and which the adapter takes)

| Grain | Where | Taken? |
|---|---|---|
| Transcribed record (Leiden-encoded edition) | `xml_inscriptions/transcribed/*.xml` (2,432) | **TAKEN** — one document each (46 textless or placeholder editions → metadata-only) |
| Translation (`div[@type="translation"]/p`, mostly without `xml:lang`) | inside each record | **TAKEN** — the -en siblings (1,561) |
| Catalogue record not yet transcribed | `xml_inscriptions/metadata_only/*.xml` (445) | **REJECTED by rule** — `discovery_skips`; specimen `CA.Berk.UC.HMA.L.8.71.7767.xml` (its edition holds the form's "Use Text Mode to encode transcriptions" note) |
| Bibliography-only stub | `xml_inscriptions/bib_only/*.xml` (563; 3 ids also in transcribed/) | **REJECTED by rule** — `discovery_skips`; specimen `IA.Grin.GC.L.S.544.xml` |
| Taxonomies, bibliography, XSLT, schematron, the Oxygen framework | `resources/`, `oxygen-author/` | rejected at the fetch (outside the cone) |

## Files

| file | why this one |
|---|---|
| `transcribed/Auct.NY.NY.priv.L.02.12.1.xml` | A Latin epitaph: four lines, TM 148295, USEP region taxonomy place, the untagged English translation; its in-file idno spells `#02` (file-name identity). |
| `transcribed/CA.Malibu.JPGM.XG.79.AE.16.xml` | An Attic vase: `mainLang="und"`, three scene textparts, a Pleiades origin, BCE bounds. |
| `transcribed/NY.NY.CU.Butl.L.39.xml` | A Columbia record with the in-file CC BY 3.0 statement → license_override `attribution`. |
| `transcribed/NY.NY.MMA.G.74.51.2314.xml` | A Cypriot-syllabary dedication: only `transliteration_ltn`/`transliteration_grk` editions (both read, segmented by subtype), `mainLang="grc-Cprt"`, the form's "unknown" 1..2 placeholder date. |
| `metadata_only/CA.Berk.UC.HMA.L.8.71.7767.xml` | The rejected not-yet-transcribed grain. |
| `bib_only/IA.Grin.GC.L.S.544.xml` | The rejected bibliography-only grain. |

All six are byte-identical whole files.
