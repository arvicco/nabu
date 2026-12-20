# Sheneset fixtures

- **Upstream:** Zenodo record 24454947, "Sheneset: A Digital TEI Edition of the Nag Hammadi
  Codices", v0.1.0, published 2026-11-23 (DOI 10.5281/zenodo.24454947; concept DOI
  10.5281/zenodo.24454946): one file, `icecocoasince2003-create/Nag-Hammadi-Library-v0.1.0.zip`,
  10,704,519 B, md5 `0359ca2cd0dbc6e021d3d0e4c6749843` (Zenodo's published checksum, verified),
  sha256 `c9a9ba235c9567f2b857f6b07d21baca897bcef452cdfd51bc29b41d6e8087d1` (the adapter's
  `RELEASE_SHA256` pin), via
  `https://zenodo.org/api/records/24454947/files/icecocoasince2003-create/Nag-Hammadi-Library-v0.1.0.zip/content`.
- **Retrieved:** 2026-12-20 (the whole zip, every member censused).
- **Licence:** the Zenodo record's license `cc-by-4.0`; the record description and every tractate
  file's `<licence>`: "The Coptic text is in the public domain. The TEI encoding and the preparation
  of the text (division into tractates, removal of conversion residue, restoration of ⲍ and ⲯ) are
  the work of the Sheneset project and are released under the Creative Commons Attribution 4.0
  International licence (CC BY 4.0)." → `license_class: attribution`. Redistributed here under CC BY
  4.0, with this attribution.
- **Layout:** mirrors the unpacked zip minus its single top-level directory
  (`icecocoasince2003-create-Nag-Hammadi-Library-2f706fa/`, which ZipFetch strips), so `discover`
  scans this directory as-is.

## Delivery grains in the zip (357 files) — and which the adapter takes

| Grain | Where | Taken? |
|---|---|---|
| Tractate, TEI P5 (one file per tractate; 39 with an automatic draft of bound groups/POS/lemma/gloss, 17 plain) | `source/nhc_fulltext_split/tei/*.xml` (56) | **TAKEN** — one document each, one passage per `<s>` segment |
| Curated second encoding of a tractate (hand-checked morphology, ja/en/fr translations) | `data/eugnostos_tei.xml` (III,3 + a V,1 frame), `data/republic_tei.xml` (VI,5) | **REJECTED by rule** — the tractate is already a document; specimen `data/eugnostos_tei.xml` |
| Greek parallel text (Plato, Republic 588b–589b, aligned to VI,5) | `data/republic_greek.xml` | **REJECTED by rule** — not a Nag Hammadi text; specimen pinned |
| Apparatus: Coptic lexicon, witness parallels, the site's document catalogue, the unit list | `data/lexicon.xml`, `data/parallels.xml`, `data/catalog.xml`, `source/nhc_fulltext_split/catalog.tsv` | **REJECTED by rule** — no text grain; all four pinned |
| The tractates serialized again | `source/nhc_fulltext_split/tsv/*.tsv` (56), `txt/*.txt` (56), `nhc_all.tsv` | **REJECTED by rule** — the same segments as the TEI; specimens for VI,7 and a VI,7 cut of `nhc_all.tsv` |
| The site and its tooling | HTML, JS, CSS, images, PDFs, Python scripts, review TSVs, change logs, `source/*.csv`/`*.tsv` working files | not a text grain — not counted |

Upstream's own count: `data/catalog.xml` lists 58 documents = the 56 tractate files + the 2 curated
encodings; `catalog.tsv` lists the same 56 units. The codices' 52 tractates minus I,1 (absent from the
project's source file) = 51, plus XI,2 split into its body and five liturgical pieces (XI,2a–e) = 56.

## Files

| file | why this one |
|---|---|
| `source/nhc_fulltext_split/tei/06-7_prayer-of-thanksgiving.xml` | Whole but for the header's `<projectDesc>` (cut in all three tractate files: project workflow prose, no data the adapter reads). Sahidic, unannotated (plain `<w>`), four `<w resp="#zp">` restored words, a colophon block (the scribal note VI,7a). |
| `source/nhc_fulltext_split/tei/11-2a_on-the-anointing.xml` | Whole but for `<projectDesc>`. Lycopolitan, the automatic draft (`<phr>` bound groups), one segment opening with a line lacuna. |
| `source/nhc_fulltext_split/tei/02-2_gospel-of-thomas.xml` | Trimmed: the header (without `<projectDesc>`), segment 16 (two `<supplied resp="#zp">` restorations) and the subscript segment 18; segments 1–15 and 17 cut, the standOff glosses cut to one. The tractate held elsewhere (coptic-scriptorium) — the overlap. |
| `data/eugnostos_tei.xml` | Trimmed: header + standOff + the V,1 frame; the III,3 witness cut. Rejected grain. |
| `data/republic_greek.xml` | Trimmed to the header and the first three Greek sentences. Rejected grain. |
| `data/lexicon.xml` | Trimmed to the header and the first ten entries. Rejected grain. |
| `data/parallels.xml` | Trimmed to the header and the first three links. Rejected grain. |
| `data/catalog.xml` | Trimmed to the header, the two curated entries and the first tractate entry (I,2). Rejected grain. |
| `source/nhc_fulltext_split/catalog.tsv` | Whole. The unit list (56 rows). Rejected grain. |
| `source/nhc_fulltext_split/tsv/06-7_prayer-of-thanksgiving.tsv`, `txt/06-7_prayer-of-thanksgiving.txt` | Whole. Rejected grain (alternate serializations). |
| `source/nhc_fulltext_split/nhc_all.tsv` | Trimmed to the header row and the VI,7 rows. Rejected grain. |

Untrimmed files are byte-identical copies of the zip members.
