# MHDBDB fixtures (Middle High German, lemmatized, concept-linked)

Retrieved 2026-12-13.

- Upstream: Zenodo record 23153903, "Mittelhochdeutsche Begriffsdatenbank
  (MHDBDB) – TEI-XML Repository: Mittelhochdeutsche Texte mit semantischen
  Annotationen", v1.1.0, published 2026-10-05, creators Katharina
  Zeppezauer-Wachauer and Klaus M. Schmidt (Universität Salzburg) —
  <https://zenodo.org/records/23153903>; one file,
  `DigitalHumanitiesCraft/mhdbdb-tei-only-v1.1.0.zip` (218,684,946 bytes,
  md5 `cb11020103e6e11a85a2130c11c19da8`, sha256
  `353d7d753d9ec8ae14dc6a93565bf69806ec4f7b15550f252746e9a0f1f18b9b`), GET
  `https://zenodo.org/api/records/23153903/files/DigitalHumanitiesCraft/mhdbdb-tei-only-v1.1.0.zip/content`.
  The zip is the project's GitHub repository at tag v1.1.0 under one top
  directory (`DigitalHumanitiesCraft-mhdbdb-tei-only-32e569d/`), stripped
  here as the adapter's fetch strips it.
- License: `LICENSE-DATA` (kept whole here): "Data License: Creative Commons
  Attribution-NonCommercial-ShareAlike 4.0 International (CC BY-NC-SA 4.0)",
  scope `tei/`, `authority-files/`, `data/`; the record's license field is
  `cc-by-nc-sa-4.0`. Each text's `<availability>` adds that the underlying
  e-texts stand under edition-specific rights.

## The delivery grains upstream serves

| Grain | What it is | Taken? |
|---|---|---|
| the archive | the zip → one top directory, the whole repository | fetched, unpacked, the top directory stripped |
| the text | `tei/<SIGLE>.tei.xml` (667) — TEI P5, every word a `<w>` with `@lemmaRef`, `@pos`, `@ana` (sense), `@corresp` (variant type) | **the document** |
| the line | `<l n>` (verse, in `<lg n>`/`<div n>`) and `<lb n/>` (prose, under `<pb n/>`, `<cb n/>`) | **the passage** |
| the word | `<w>` | rides the passage (`tokens`: form, lemma, lemma_id, pos, sense, concepts) |
| the restricted text | the 9 texts whose header says `<availability status="restricted">` with `<ab type="display" n="no-print"/>` | **rejected**, skipped by rule; specimen `tei/HUB1.tei.xml` (header only) |
| the lexicon | `authority-files/lexicon.xml` (43,710 lemmata with senses → concepts) | read: resolves each token's lemma and concepts |
| the other authority files | `concepts.xml`, `genres.xml`, `works.xml`, `persons.xml`, `names.xml`, `variants.xml`, `contributors.xml` | not read — the header of each text carries the genre labels, author and work ids it needs |
| the search indexes | `data/*.json.gz` (4, derived from the two trees above) | **rejected**, counted; specimen `data/horses-index.json.gz` (whole) |
| the JSON API | `api/texts/<SIGLE>.json` (667 + `index.json`) and `api/{lemmata,concepts,…}/` — projections of the headers and authority files | **rejected**, the per-text records counted; specimen `api/texts/ABG.json` (whole) |
| the working table | `docs/data/linecode-templates.csv` (665 rows) — the project's per-text table; its `Datum von`/`Datum bis` columns date 22 texts | read: composition dates |
| the application | `assets/`, `scripts/`, `playground/`, `*.html`, `docs/` … | not text |

## The files here

- `tei/PZ.tei.xml` — Parzival (Leitzmann): the whole header (its note
  "Entstanden ca. 1200-1210."), Dreißiger 1 lines 1–8 with the book I
  milestone. Byte-verbatim prefix, open elements closed.
- `tei/NLC.tei.xml` — Nibelungenlied C (Hennig): the whole header, the heading
  line `<l n="h_1">` inside `<head>`, stanzas 1–2 (lines with `<caesura/>`).
- `tei/ABG.tei.xml` — Meister Eckhart, Von der Abgeschiedenheit (Quint): prose;
  the heading lines `h_1`–`h_5` on page 400, page 401 lines 1–10, page 402
  line 1 (the `<pb>` inside the heading, the page turn inside the paragraph).
- `tei/WZB.tei.xml` — the Wenzelsbibel (the one text under "CC BY-NC-SA 3.0
  AT" with its own licence URL, langUsage gmh + la + cs): pages and columns
  (`<pb n="1r"/><cb n="a"/>`), and an unnumbered `<l>` wrapping `<lb>` lines.
  Spliced at element boundaries: lines 1–176, the 2r page and column breaks
  (1248, 1249, 1429), lines 1727–1765; open elements closed.
- `tei/HUB1.tei.xml` — a restricted text's header (`status="restricted"`,
  `no-print`), the body emptied: the edition is under copyright and only the
  header is needed for the skip rule.
- `authority-files/lexicon.xml` — the 137 entries the fixture texts reference.
- `docs/data/linecode-templates.csv` — the header row and the NLC, PZ, ABG rows
  (NLC's `Datum von 1190`, `Datum bis 1200`, `Datum Abweichung 10`).
- `api/texts/ABG.json`, `data/horses-index.json.gz` — rejected-grain specimens.
- `LICENSE-DATA` — whole.
