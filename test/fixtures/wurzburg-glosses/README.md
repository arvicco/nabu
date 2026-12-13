# wurzburg-glosses fixtures

`Wb_Content_1_0.json` — a TRIM of the single data file of Adrian Doyle,
*Würzburg Old Irish Glosses*, v1.0 (2021-09-14), Zenodo record 5508250
(concept record 5508249; doi 10.5281/zenodo.5508250):

https://zenodo.org/api/records/5508250/files/Wb_Content_1_0.json/content

Retrieved 2026-12-13. Full file 2,761,872 bytes, Zenodo md5
6d70378601c0267c4e2fe347df27c7c0 (verified), sha256
1894d4bc6d0492284e0a41384228660eb425fd6372bf165f422ca0bf1b77f32b — 14
epistles, 142 epistle-folio entries over 133 MS columns, 3,648 glosses.

Licence: the Zenodo record's license field `cc-by-4.0` (Creative Commons
Attribution 4.0 International). The record: "The digital text and other
data was created by Adrian Doyle in 2018 with funding from the National
University of Ireland Galway through the Digital Arts and Humanities
Scholarship, and with the kind permission of the Dublin Institute for
Advanced Studies." These values are redistributed under that licence.

## Delivery grains

Upstream serves ONE grain: the whole JSON file (the record holds no other
file). Inside it: epistle → folio column ("f. 1a") → gloss. The adapter
takes the MS column as the document and the gloss as the passage; no
grain is rejected.

## The trim

The JSON structure is kept (epistle objects with "epistle" + "folios",
folio objects with "folio" + "glosses"); of the glosses only these are
kept, every key and value byte-for-byte as upstream has it (the file is
re-serialized with upstream's 4-space indentation):

- Romans f. 1a: glosses 1, 2 (footnotes; Latin code-switching)
- Romans f. 1b: "10, 11" (a joint number), 16 ("No translation available.")
- Romans f. 2a: 8a (an inserted number), 21 (the column's last)
- Romans f. 2b: the five array positions 0, 1, 2, 23, 24 — numbers 22, 23,
  1, 22, 23: upstream files Rom. III. 14's two glosses at the column head
  numbered 22/23, continuing f. 2a, before the column restarts at 1
- Romans f. 4a: 1 ("romani" — a wholly Latin gloss)
- Romans f. 7c: 11 (Hand One (Prima Manus)), 16
- 1 Corinthians f. 7c: 17 (the column straddles two epistles; upstream's
  "No Chapter or Verse Information Available" reference)
- 1 Corinthians f. 8d: 3 ("Hand One (Prima Manus) and Hand Two")
- Hebrews f. 33a: 1 (Hand Three)

17 glosses in 8 columns.
