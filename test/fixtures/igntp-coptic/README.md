# igntp-coptic fixtures

Real transcriptions of Coptic New Testament manuscripts made for the
Editio Critica Maior and deposited in the University of Birmingham's
eData repository, retrieved 2026-12-26 (`robots.txt` disallows only
`/cgi/`):

- record 1042, "Transcriptions of Sahidic Coptic manuscripts of John"
  (2023-12-19, doi:10.25500/edata.bham.00001042): "XML transcriptions of
  150 Sahidic manuscripts of the Gospel according to John produced by
  Dr. Hans Förster and colleagues at the University of Vienna" — ONE GET of
  `https://edata.bham.ac.uk/1042/1/sahidic-john-transcriptions.zip`
  (1,440,101 B, md5 `3c3985a2582e75491815e40d5ffd421d` = the record's,
  sha256 `a6320dcf335565a053db70fa1a9a62e750b2880581ac3e2a84a4d958e55033da`);
- record 1271, "Transcriptions and Synopsis of Galatians in Sahidic
  Coptic" (2025-05-02), 16 manuscript files; record 1272, the same for
  Ephesians (2025-05-07), 16 files; record 1273, "Transcriptions of
  selected Coptic manuscripts of the Pauline Epistles" (2025-05-08), 13
  whole-manuscript files (J. Delhez, S. Moawad, F. Feder, H. Strutwolf) —
  45 GETs, one per file, 2 s apart.

**License:** every record states "Licence: Creative Commons: Attribution
4.0" (https://creativecommons.org/licenses/by/4.0) on each file. The John
headers: "Licensed under a Creative Commons Attribution 4.0 International
License (CC BY 4.0): available for re-use provided attribution is made to
the original creators and an indication is given of any changes made." The
Pauline headers: "This work is licensed under a Creative Commons
Attribution-ShareAlike 4.0 International License" (a link to
https://creativecommons.org/licenses/by-sa/4.0/), "(C) 2025 Akademie der
Wissenschaften zu Göttingen", "(C) 2025 AHRC-DFG Project The Earliest
Translations of the Pauline Epistles" — the Pauline fixtures are kept
under CC BY-SA 4.0. Both → `attribution`.

## Upstream's delivery grains (enumerated at fixture time)

| Grain | Where | Taken? |
|---|---|---|
| `sahidic-john-transcriptions/04_<siglum>.xml`, one TEI file per manuscript of John (150) | record 1042's zip | **yes** — one document each |
| `coptic.xsl` (a stylesheet), `__MACOSX/` forks | the same zip | no — never unpacked |
| `NT_COP_<siglum>_Gal.xml` / `NT_COP_<siglum>_Eph.xml`, one per manuscript | records 1271, 1272 (single files) | **yes** — one document each |
| `<siglum>.xml`, a whole manuscript's Pauline text (Romans to Hebrews) | record 1273 (single files) | **yes, per book** — one document per book it holds; a book the per-book records serve for the same manuscript (Galatians, Ephesians) is **skipped by rule** (specimens: `paul/ly3.xml`'s Galatians, `paul/sa507.xml`'s Ephesians) |
| `Galatians-synopsis.xml/.html`, `Ephesians-synopsis.xml/.html` | records 1271, 1272 | no — derived from the files |

Reconciliation: John — 150 described = the zip's 150 `04_*.xml`, all
accepted; one, `04_sa296.xml`, carries sa 296's text (pages `P65r-sa296` …)
under a header copied from sa 294 (title, n, smr and NTVMR sigla,
msIdentifier) and is refused at parse, so 149 load. Galatians 16 and
Ephesians 16 listed = accepted. Record 1273: 13 files → 21 manuscript ×
book documents + 22 pairs skipped (served per book). Dry parse: 202
documents / 15,572 passages.

## Files

Trimmed with a Nokogiri script (header kept as is; listed abs kept whole;
other abs removed; each kept ab's opening pb/cb restored; empty divs
removed).

- `john/04_sa452.xml` — WHOLE: sa 452, John 1:1 (no holding in the
  header — only the smr and NTVMR sigla).
- `gal/NT_COP_ly3_Gal.xml` — WHOLE: ly 3 (P. Mich. inv. 3535), the
  Lycopolitan witness, Gal 5:11–6:1 in page-split parts; its CC BY-SA
  CDATA header with a `<br/>` inside the copyright line.
- `eph/NT_COP_sa16L_Eph.xml` — WHOLE: sa 16L, a lectionary, Eph 2:13–18.
- `eph/NT_COP_sa507_Eph.xml` — TRIMMED to Eph 2:15–16.
- `paul/ly3.xml` — WHOLE: ly 3's whole-manuscript file, which holds
  Galatians only — every book of it served by `gal/`.
- `paul/sa507.xml` — TRIMMED to Eph 2:15–16 and Phil 3:4–5: its Ephesians
  is served by `eph/`, its Philippians becomes the document
  `phil:sa507`.

## Re-cut

Download the zip / files (the URLs above), check each sha256 (declared in
`Nabu::Adapters::IgntpCoptic::DEPOSITS`), and trim as described.
