# DFHG fixtures

Real upstream files from the Digital Fragmenta Historicorum Graecorum
(University of Leipzig, ed. Monica Berti), retrieved 2026-12-13 from the
master branches of the six repositories:

- https://github.com/dfhg-project/volume_1
- https://github.com/dfhg-project/volume_2
- https://github.com/dfhg-project/volume_3
- https://github.com/dfhg-project/volume_4
- https://github.com/dfhg-project/volume_5_1
- https://github.com/dfhg-project/volume_5_2

Licence: CC BY-SA 4.0 — every EpiDoc header's `<licence
target="http://creativecommons.org/licenses/by-sa/4.0/">` ("Available under a
Creative Commons Attribution-ShareAlike 4.0 International License") and each
README ("Contents of the DFHG project are licensed under a Creative Commons
Attribution-ShareAlike 4.0 International License").

## Delivery grains upstream serves (per repository)

| grain | path | taken? |
| --- | --- | --- |
| EpiDoc file per historian — the edition's divs, page breaks and every record (`<cit>` fragment witness: `<bibl>` witness, `<quote>` text, translation and commentary notes; `<p>` extant-text paragraph) | `data/epidoc_xml/<AUTHOR>.xml` | **the document** (636 files, 8,213 `<cit>`, 2,139 `<p>`) |
| flat XML export of the same records (`<fragment>` / `<extant_text>`) | `data/xml/<AUTHOR>.xml` | rejected — the lossier serialization (635 files, one a 47-byte malformed stub; 8,162 fragment records); outside the sparse cone, counted by rule in `discovery_skips` when present |
| LOFTS urn → CITE urn concordance (volumes 1–3) | `lofts_cite_urns_dfhg<N>.csv` | rejected — the CITE urn is a repeating per-author number; outside the cone |
| README (licence provenance) | `README.md` | fetched, not parsed |

## Files (whole, untrimmed, except the CSV)

- `volume_1/data/epidoc_xml/ACUSILAUS.xml` — Acusilaus of Argos: fragment 1
  under three witnesses (Plato, the Theocritus scholia, Damascius), a Latin
  quotation (Narcissus flos), Greek quotations with Müller's Latin.
- `volume_1/README.md` — the volume's README, verbatim.
- `volume_1/lofts_cite_urns_dfhg1.csv` — the concordance's header and first
  five rows (trimmed; rejected-grain specimen).
- `volume_2/data/epidoc_xml/ARISTAGORAS_MILESIUS.xml` — a witness-only
  record (fragment 10: a bare pointer to Diogenes Laertius).
- `volume_2/data/epidoc_xml/ANAXIS_BOEOTUS.xml` — a name-only historian:
  one empty record (skipped by rule).
- `volume_2/data/xml/ANAXIS_BOEOTUS.xml` — the same historian in the flat
  export (rejected-grain specimen).
- `volume_2/data/epidoc_xml/DIONYSIUS_HALICARNASSENSIS.xml` — extant-text
  paragraphs (Greek + Latin), one of volume 2's whole histories outside
  the volume's stated span.
- `volume_3/data/epidoc_xml/C._ACILIUS_GLABRIO.xml` — a dotted file name
  (author urn `fhg.3.c_acilius_glabrio`), Latin quotations from Cicero.
- `volume_5_2/data/epidoc_xml/GREGOIRE_MAGISTROS_DUC_DE_LA_MESOPOTAMIE.xml`
  — Langlois' French with no Greek original (the rendering is the text).
