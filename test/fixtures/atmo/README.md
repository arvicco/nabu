# atmo fixtures

Retrieved 2026-09-28 from uyghur.linguistics.indiana.edu (ATMO —
Annotated Turki Manuscripts from the Jarring Collection Online;
license page verbatim: "Everything produced by the project … is
licensed under a Creative Commons Attribution-ShareAlike 4.0
International License.").

- `index.xhtml` — the manuscripts index (18 transcript.xml links —
  the fetch manifest; facsimile-only XMLs stay upstream by design).
- `Jarring_Prov_2.transcript.xml` / `Jarring_Prov_24.transcript.xml`
  — real TEI P5 transcripts trimmed to the header + first 3
  tei:surface elements (of 96 / 80). Shape: surface[@n = folio side
  "1a"] → atmo:page → zones (atmo:main body; atmo:top endorsements/
  folio numbers) → tei:line[@n] with atmo:lit (Perso-Arabic, the
  served text) + atmo:lat (Latin transliteration, annotation layer).

## Route change (2026-12-13)

The project host has been retired: every path on
uyghur.linguistics.indiana.edu answers 301 to the Archive-It capture of
2026-09-16 (collection 219). The manifest URLs now name the capture's
verbatim-bytes form,
`https://wayback.archive-it.org/219/20260916124811id_/https://uyghur.linguistics.indiana.edu/manuscripts/<file>`
(each file redirects to its own nearest capture timestamp). Compared on
2026-12-13: the capture's `index.xhtml` (sha256
`28b87b1b32cf2db6701bde6911dcca43c7f998661f277eeea119b5aebdd1257b`) and
all 15 published transcripts are byte-identical to the copies fetched from
the live host on 2026-09-28, so these trims are trims of the capture too.
The capture rate-limits bursts (429 "Rate limit reached" after about five
requests a few seconds apart); a 20-second pace served every file.
