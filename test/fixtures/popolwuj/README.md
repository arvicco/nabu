# popolwuj fixtures

Retrieved 2026-12-25 from https://github.com/Multepal/popolwuj-original, branch
`master` at commit `b97020ee7ae2c877e459dcdd3e3ca31162c3f740` (2022-05-11): the
Multepal project's TEI of the Popol Wuj (University of Virginia), after Newberry
Library, Ayer MS 1515, vol. 2 — the copy Francisco Ximénez made in 1701–1703.
Licence, the repository's LICENSE (MIT), verbatim: "Copyright (c) 2018 Multepal
/ Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction …" with the notice kept. The text is keyed
by hand by the project's encoders, after the transcription of the Ohio State
University Libraries' online edition (the file's sourceDesc).

## File

`xom-all-flat-mod-pnums.xml` — the edition file (810,889 bytes upstream),
TRIMMED: the teiHeader and both column divs kept whole in structure, only seven
paragraphs per column left (K'iche' p01, p02, p03, p16, p88 and the two
unnumbered paragraphs after p88; the Spanish paragraphs pointing at the same
ones). Re-serialized through Nokogiri after the cut (15,726 bytes). What it pins:
a marginal chapter heading inside p01 (not text), hyphenated line ends
(`<pc> –</pc>`) inside p02, the folio change 1r → 1v inside p02, a struck letter
(`<del>`) in p16, `<choice>` abbreviations, Multepal topic tags (`<rs ana>`), and
the unnumbered paragraphs keyed after p88.

## Delivery grains

| grain | taken? |
|---|---|
| `xom-all-flat-mod-pnums.xml` — the K'iche' column (`div xml:lang="quc"`) | **the document** `urn:nabu:popolwuj:ximenez`, passage = paragraph |
| the same file's Spanish column (`div xml:lang="spa"`) | **the sibling** `urn:nabu:popolwuj:ximenez-es`, same keys |
| `xom-all-flat-mod-pnums-lbids.xml` and its `-SAVE` copy — the same text with line ids | not fetched (outside the sparse cone); counted as a rule skip if ever found |
| `escolios/` — Ximénez's Spanish Escolios, folios 1–6 only | not fetched |
| `multepal/` (annotations, snippets, topics), the HTML renderings, `trash/`, `facsimiles/`, `assets/` | not fetched |

The sparse cone takes the edition file, LICENSE and README only, so no rejected
grain reaches the workdir and none is pinned here; the adapter test writes a
stray `-lbids` file into a temporary copy to assert the rule skip.

Upstream's count: the repository advertises none. The whole file holds 155
K'iche' paragraphs and 138 Spanish (dry parse 2026-12-25), ff. 1r–56v.
