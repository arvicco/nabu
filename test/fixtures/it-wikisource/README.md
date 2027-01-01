# it-wikisource fixtures

Real api.php captures from it.wikisource.org, retrieved 2027-01-01
through the adapter's own fetch (a scratch subclass whose cone was these
titles; never canonical/), stored in the adapter's envelope shape
(`pages/<pageid>.json`: title/pageid/ns/revid/timestamp/wikitext
verbatim + "cone" + "html" (`action=parse&oldid=<revid>`) on admitted
pages). The "cone" value of each envelope was set to the provenance the
full cone walk gives that page (the narrow fetch records "title").

## Delivery grains upstream serves

- **The main-namespace page** (a novella, a chapter, a poem) — the
  document. The Decameron's pages transclude its scan pages through a
  `<pages index>` tag (the server rendering is where they resolve); the
  Milione, Canzoniere and Lentini pages carry their text in the
  wikitext. Each page states its own proofreading level
  (`{{Qualità|avz=…}}`), recorded per document.
- **The scan page** (`Pagina:<file>/<n>`, namespace 108) and **the scan
  Index** (`Indice:<file>`, namespace 110) — read only through the
  rendering; the Index fields (Massera, Laterza, Bari 1927) were read
  once for the census and stand in the adapter's WORKS.
- Rejected main-namespace grains, each with a specimen here: a work's
  root (its table of contents — EXCLUDED_TITLES), a Decameron day page
  (the day's title leaf and rubric list — EXCLUDED_TITLES), the
  editor's apparatus (Massera's Nota and indexes — APPARATUS_SEGMENT).

## Files

- `pages/1721.json` — Decameron, Giornata prima, Novella terza
  (Melchisedech and the three rings), `<pages index="Boccaccio -
  Decameron I.djvu">`, proofread 100%. Whole.
- `pages/11397.json` — Milione, chapter 5, proofread 75%. Whole.
- `pages/2278.json` — Canzoniere 1, "Voi ch'ascoltate in rime sparse il
  suono", with its `{{R|n}}` verse numbers, proofread 75%. Whole.
- `pages/60611.json` — Giacomo da Lentini, "Guardando basalisco
  velenoso", under the wiki's "Dubbie attribuzioni" section. Whole.
- `pages/1713.json` — the Decameron root (excluded). Whole; no rendering
  (an excluded page is never rendered).
- `pages/1715.json` — Decameron, Giornata prima (excluded). Whole; no
  rendering.
- `pages/525667.json` — Decameron, Nota (apparatus). Whole; no rendering.

Re-cut: run the adapter's fetch on a scratch subclass whose CONE titles
are the pages above, into a scratch directory, and copy the envelopes —
or by hand: prop=revisions (rvslots=main) for the titles, then
action=parse with oldid=<revid> for the admitted pages.
