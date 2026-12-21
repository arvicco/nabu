# cab-manuscripts fixture

REAL samples of the Corpus Avesticum Berolinense's manuscript
transliterations (the Manuscript Transliteration Viewer,
https://cab.geschkult.fu-berlin.de/exist/apps/cab/pages/tools/manuscript_full_viewer.html),
retrieved 2026-12-21. Licence: the site-wide CC BY-NC-SA 4.0 notice
(Alberto Cantera) — redistributable with credit.

## Delivery grains

- The ceremony listing,
  `modules/get_manuscripts.xql?type=<type>` for the viewer's five types
  (yasna, rapithwin, visperad, videvdad, vishtasp): a `<div>` of
  `<option>` manuscript numbers. A census, never a document (the adapter
  writes the ids into `map/listing.json`). Pinned whole:
  `api/get_manuscripts-yasna.xml` (21) and
  `api/get_manuscripts-vishtasp.xml` (13).
- The manuscript transliteration,
  `modules/get_manuscripttranslit.xql?manuscript=<type>/<number>` —
  TAKEN, one document each. Pinned, cut, under `canonical/manuscripts/`
  (the adapter's workdir layout):
  - `yasna/0005.xml` from the full answer (1,021,956 bytes, 3,363 blocks):
    the stanzas Y0.5 (a nērang in red), Y0Header, Y0.6 (an `<app>`
    correction, words split across `<lb break="no"/>`), Y0.8, Y0Intro (a
    New Persian block), Y1.12 (a `<gap>`) and Y27.11 (an empty original
    reading, a block whose id repeats the stanza's);
  - `vishtasp/5010.xml` from the full answer (249,028 bytes): the stanzas
    VytVrS0Intro (a word-unit gap) and VytVrS0.1.
- The viewer's per-passage selection (the third select): the same
  transliteration cut by stanza — not taken.

The cut is a DOM cut (Nokogiri): every other stanza and its heading wrapper
removed, chapter wrappers left without a kept stanza removed, every `<pb>`
removed except the one before the first kept stanza; the kept nodes
serialize as upstream wrote them.

## Refresh

GET the two listings and the two manuscripts above, then cut the
manuscripts to the named stanzas by the rule just given.
