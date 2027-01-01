# gloss-vibe fixtures

`glossvibe.bvi.xml` — a TRIM of the one TEI file of Bernhard Bauer's
*Gloss-ViBe* edition of the Vienna Bede (Vienna, Österreichische
Nationalbibliothek, Cod. 15298; University of Graz, GAMS object
o:glossvibe.bvi, issued 2023):

https://gams.uni-graz.at/o:glossvibe.bvi/TEI_SOURCE

Retrieved 2026-12-31. Full file 1,349,189 bytes, sha256
202e34b9cf48eabd06d6e56c2c8289b9c6d6bb9c0220d51616fcc0dbe0f198d3, 15,802
lines.

Licence: the file's own `<availability>`: `<licence n="text"
target="https://creativecommons.org/licenses/by/4.0">Creative Commons BY
4.0</licence>` (the facsimile likewise). This excerpt is redistributed
under it.

## Delivery grains

The GAMS object serves the TEI (the TEI_SOURCE datastream), the page
images over IIIF and an HTML rendering; the adapter takes the TEI only
(the others are renderings of the same edition, never requested). Inside
the TEI: the teiHeader, a `<facsimile>` of eight surfaces (line zones of
the page images — not text, not taken), and the body's 13 chapter
`<div>`s. Document = chapter, with the Bede lines (leaf `<ab>`) and the
glosses (`<gloss xml:id>`) as passages; the parallel glosses of the
three other witnesses (`<rdg xml:id>`) form a second document per
chapter (`VII-parallel`), because the file's witness list dates none of
those manuscripts and the chapter's date is the Vienna codex's. Rejected by rule, with real specimens
in this slice: the Old Irish glosses corph already holds (17 here, each
with its `<ref type="CorPH">`, and BVi.01c16.12, which is S0058-12
without a reference), the signes de renvoi (19), the scribal corrections
(7, carried on the chapter instead) and the numbers and unlabeled marks
(3). No Karlsruhe Irish reading falls in these two chapters.

## The trim

Kept byte for byte: lines 1–984 (the whole teiHeader, `<facsimile>` and
its first surface `facs_1`), lines 3414–6499 (the facsimile's close, the
opening of `<text>`/`<body>`/`<div>` with the first page and column
breaks, and chapters VII "De Nocte" and VIII "De Hebdomada" whole —
fol. 1r to fol. 1v), then lines 15799–15802 (the closing `</div>`,
`</body>`, `</text>`, `</TEI>`). Surfaces 2–8 and chapters VIIII–XXII are
cut. The slice holds 225 passages: 150 Bede lines, 30 Vienna glosses (29
Latin, 1 new Irish — BVi.01c22a) and 45 parallel glosses (42 Latin, 3
Old Breton).
