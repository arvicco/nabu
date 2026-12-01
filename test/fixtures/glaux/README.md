# GLAUx fixture

Real bytes from the GLAUx corpus (github.com/alekkeersmaekers/glaux, `main`),
retrieved 2026-07-24. GLAUx = "the Greek Language Automated" — ~20M tokens of
Ancient Greek, automatically annotated for morphology, syntax, lemmas, animacy
and word senses (Keersmaekers 2021, doi:10.18653/v1/2021.lchange-1.6).

## Layout (mirrors the upstream sparse cone the adapter fetches)

- `xml/0003-002.xml` — a complete small work (the μνῆμα epigram; 4 sentences,
  36 tokens). Carries elliptic reconstruction tokens (`form="E"
  artificial="elliptic"`), `animacy` and `sense` semantic layers, and the
  citation attributes `div_book` / `div_chapter`. The whole file, untrimmed.
- `xml/0004-002.xml` — a larger single work (84 sentences), whole, for a
  broader parse and NFD-variety coverage.
- `xml/0031-025.xml` — 3 John (PROIEL-annotated), cut 2026-11-30 from the
  synced tree, TRIMMED to three consecutive real sentences (struct_id
  525345-525347, upstream ids 13-15) kept byte-for-byte (NFD intact) inside
  the real `<treebank>` wrapper: `analysis="auto"`, `analysis="manual"`,
  `analysis="auto"`. The mixed-document case: the hand-annotated sentence
  indexes gold, its automatic neighbours stay silver. Upstream quirk kept:
  the manual sentence lemmatizes κακοποιῶν as ἀγαθοποιέω. This file carries
  `div_section` (no div_book/div_chapter), so it mints no citation.
- `metadata.txt` — the upstream per-text metadata table, TRIMMED to the header
  plus six real rows (kept byte-for-byte, tabs preserved):
  - `0003-002`, `0004-002` — the two fixture works (CC BY-SA 4.0, no manual
    treebank → inherit the source's `attribution` class, no override).
  - `0068-001` — CC BY-NC-SA 4.0 source text → `license_override: nc` (the
    NC-source slice of the D44-a census).
  - `0016-001` — CC BY-SA 4.0 source, but manual annotation from **PROIEL**
    (CC BY-NC-SA 3.0) → `nc` (the NC-annotation slice).
  - `0028-001` — CC BY-SA 4.0 source, but manual annotation from the **Gorman**
    trees (CC BY-NC-SA 4.0) → `nc` (the other NC-annotation slice).
  - `0031-025` — the mixed fixture work: CC-BY-SA 3.0 source, PROIEL manual
    annotation → `nc` (the gold tier never changes the licence).

## Delivery grains

Upstream serves one XML file per work (the document grain the adapter takes),
with sentences inside; every sentence carries `analysis="auto"` or
`analysis="manual"` (the corpus at the 2026-11-30 census: 891,187 auto,
77,899 manual sentences, the manual ones in 134 of 1,421 works).

## Encoding

GLAUx is encoded in **Unicode NFD** (the README states this explicitly:
diacritics are separate combining characters). The adapter NFC-normalizes at the
boundary (house rule). E.g. the first form `μνῆμα` arrives as
`μ ν η U+0342(perispomeni) μ α` and normalizes to `μ ν ῆ(U+1FC6) μ α`.

## License

"Most of the data is available under a CC BY-SA license but some texts are more
restrictive (e.g. CC BY-NC): the license of each source text is also specified
in the metadata file." Per-text license honored at parse; see the adapter's
census comment for the corpus-wide distribution.
