# ca-wikisource fixtures

Real api.php captures from ca.wikisource.org, retrieved 2026-12-27
through the adapter's own fetch (a scratch subclass whose cone was these
titles; never canonical/), stored in the adapter's envelope shape
(`pages/<pageid>.json`: title/pageid/ns/revid/timestamp/wikitext
verbatim + "cone" + "indexes" (each `<pages index>` Index's
title/pageid/revid and stated fields) + "html" (`action=parse&oldid=<revid>`)
and "page_quality" (the ProofreadPage level histogram) on admitted pages).
The "cone" value of each envelope was set to the provenance the full
cone walk gives that page (the narrow fetch records "title").

## Delivery grains upstream serves

- **The main-namespace page** (a chapter, a poem, a book of a work) —
  the document. Its text is a transclusion of scan pages, through a
  `<pages index>` tag or the `{{Pàgina}}` template; the server rendering
  is where both have resolved.
- **The scan page** (`Pàgina:<file>/<n>`, namespace 102) — read only
  through the rendering; its proofread level is recorded per document.
- **The scan Index** (`Llibre:<file>`, namespace 104) — evidence only
  (its embeddedin list draws the cone; its fields ride the envelope).
- Rejected main-namespace grains, each with a specimen here:
  the editions' title pages, contents and editors' prefaces (EXCLUDED_TITLES),
  editorial apparatus (tables, glossaries, rubric lists, edition notes —
  APPARATUS_SEGMENT), and pages keyed by hand outside the scan (unscanned).

## Files

- `pages/24302.json` — Ausiàs March, "Veles é vents han mon desig
  cumplir" (poem XL), the 1884 Fayos edition, `<pages index>`, three
  level-3 scan pages. Whole.
- `pages/16928.json` — Desclot, Capítol CI, transcluded by the
  `{{Pàgina}}` template (two level-3 scan pages). Whole.
- `pages/26667.json` — Pere el Cerimoniós's chronicle, the
  "Introducció" (the king's own prologue, "Non nobis, Domine…"): one
  12,000-character paragraph across six scan pages — the split-at-page
  case. Whole.
- `pages/24214.json` — the 1884 editor's dedication (excluded). Whole; no
  rendering (an excluded page is never rendered).
- `pages/24608.json` — the March table of poems (apparatus). Whole; no
  rendering.
- `pages/20507.json` — Tirant lo Blanch I, Capítol 163: keyed by hand in
  a modern spelling, no scan transcluded (unscanned). Whole; no
  rendering.

Re-cut: run the adapter's fetch on a scratch subclass whose CONE is the
titles above, into a scratch directory, and copy the envelopes — or by
hand: prop=revisions (rvslots=main), prop=revisions on each `<pages
index>` Index (redirects=1), action=parse with oldid=<revid> for admitted
pages, prop=templates (tlnamespace=102) + prop=proofread for the levels.
