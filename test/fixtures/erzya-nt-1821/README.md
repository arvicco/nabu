# erzya-nt-1821 fixtures

Retrieved 2026-12-23 from github.com/rueter/emerald at commit
a6b1c7b893f692e0fe3f0d6013697bea1a2215fb (the repository's last push,
2022-07-13), directory `emerald/myv_new-testament_1821-1827/`.

Licence: no LICENSE file; the directory README asks for the citation
"Olga Erina & Jack Rueter & Rimma Averyanova. (2019, April 5). Erzya New
Testament 1821--1827 (Version v0.5)", doi:10.5281/zenodo.2629443. The
prints of 1821 and 1827 are public domain by age.

## Delivery grains (everything the directory serves)

| file | bytes | what | adapter |
|---|---|---|---|
| `myv-NT-1821_XML02.xml` | 2,073,598 | the New Testament, well-formed, sentence ids | TAKEN — a document per book + the title page |
| `myv-Bible_Books-vrtxml_1821-1827/myv-41_MAT-1821_vrt.xml` | 940,855 | Matthew as VRT (word, lemma, pos, msd) | read as Matthew's token layer |
| `myv-NT-1821_XML01.xml` | 2,051,179 | an earlier rendering, no sentence ids, not well-formed | SKIPPED BY RULE |
| `Bible-New-Testament_myv_1821.html` | 2,064,766 | HTML presentation | SKIPPED BY RULE |
| `ErzianNewTest1821.html` | 2,045,514 | HTML presentation | SKIPPED BY RULE |
| `README.md` | 1,633 | prose | SKIPPED BY RULE |

## The trims (whole lines, verbatim)

- `myv-NT-1821_XML02.xml` — lines 1–46 (the head, the title page, the
  Matthew book open and Matt 1:1–5), 414–416 (a `</p>`, blank,
  `</chapter>` close, reused), 362–367 and 390–401 (Matt 9: the
  repeated ids 9.26 and 9.27), 414–416, 1446 (`</book>`), 1447–1457 and
  1474–1476 (Mark 1:16 and the doubted "b.MRK.1.16?"), 414–416, 1446,
  6481–6516 (Jude, whole) and 10150–10156 (the file's close).
- `myv-41_MAT-1821_vrt.xml` — its first four lines, the sentence blocks
  b.MAT.1.1–1.5 and b.MAT.9.25–9.27 verbatim, the chapter and text
  closes.
- `myv-NT-1821_XML01.xml` — its first 40 lines (the rejected grain's
  specimen).
- the two HTML files — their first 3,001 bytes (specimens).
- `README.md` — verbatim.
