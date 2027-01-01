# crm14 fixtures

Real answers of the search application of middelnederlands.nl (the
Corpus Van Reenen–Mulder, CRM14, and the Corpus Gysseling; Instituut voor
de Nederlandse Taal and Meertens Instituut), retrieved 2027-01-01 — single
POST requests of JSON to `https://www.middelnederlands.nl/zoeken/search/api/`,
each at least a second apart, under a `nabu/<version> (+https://nabu.ac)`
User-Agent. Every one answered HTTP 200, no login, no challenge. The tree
has the shape the adapter's fetch leaves in `canonical/crm14/`.

The calls are the ones the site's own search application makes
(`/zoeken/layout/javascript/SearchResult.js`: `$.ajax` POST of
`{"type", "initial", "request", "settings"}` as JSON; the item page
`/zoeken/search/item/?id=<uniqueID>` is an empty shell that makes the
doc-content call).

**Etiquette (read first-hand the same day):** `robots.txt` disallows
`/zoeken/` for every agent; the owner has ruled a robots file no bar to
this fetcher. No rate is documented.

**Licence:** none stated. The corpus page (`/corpora/crm14/`) and the
colophon (`/colofon/`) name the builders (Pieter van Reenen, Maaike
Mulder), the transcribers and the archives, and state no terms, grant or
reservation; no download is offered, and INT's taalmaterialen catalogue
and Zenodo hold no deposit. The charters are pre-modern texts; the
transcription and annotation are modern scholarly work. These few answers
are kept as test material only.

## Upstream's delivery grains (enumerated at fixture time)

| Grain | Where | Taken? |
|---|---|---|
| The listing: 1,000 charter rows an answer (title, subtitle `CRM - oorkonde`, uniqueID), numFound 3,856 | `type: documents`, `request: {type: simple, prefix: lemma, text: "", f_collection: ["CRM"]}`, `settings: {start, number: 1000}` | **yes, as the census** (four pages) |
| One charter's whole token stream, 2,000 positions an answer: every token's layers (t0 original spelling, t expansion, lemma, pos, code, feat.*), the sentence (`s`) and clause (`sc`) ranges, the `part` sets, and the charter's record (year, localizationLatLng, type) | `type: doc-content`, `request: {type: simple, prefix: lemma, id: <uniqueID>}`, `settings: {start, number: 2000}` | **yes — the document grain**; a second page only past 2,000 positions (one charter) |
| The Corpus Gysseling (CGR, 2,099 13th-century texts) on the same application | the listing without the CRM filter | **no** — the listing request's own collection filter never serves it; held as `corpus-gysseling`. A row of another collection found in a listing would be rejected by rule (`other-collection`) |
| doc-kwic, doc-metadata, doc-stats; the hit, group, stats and map analyses | other `type` values | no — views of the same index |
| The item page | `/zoeken/search/item/?id=<uniqueID>` | no — an empty HTML shell; carried as the permalink |

**Reconciliation (2027-01-01):** numFound 3,856; the four listing pages
(start 0, 1000, 2000, 3000 → 1,000 + 1,000 + 1,000 + 856 rows) carry
3,856 unique uniqueIDs, every subtitle `CRM - oorkonde`. The corpus
statistics (`type: stats`): 1,160,588 positions, min 17, median 252, max
2,533 a charter; a kwic listing of the lemma `en` (present in all 3,856)
gave each charter's documentMaxPosition — only Henis 1397 (2,533) passes
2,000. Two rows share a title (Breda K160p nr.1354-01, uniqueIDs
7a1af79b… and 06d452db…; their doc-content answers are both 74,795
bytes). One title gives the Kloeke code alone: `Oorkonde - 1394 - E109P -
nr.1394-06` (its neighbour in the listing is `Amsterdam, Noord-Holland
(E109p) - nr.1394-05`), and its record carries no coordinates.

## Files

- `listing/0000.json` — the listing answer at start 0 with 3 of its 1,000
  rows (rows 0, 1 and 435, in upstream order: Halen 1380-01, Halen
  1381-01, Henis 1397-01); everything else verbatim (numFound 3856, the
  facet counts). The trim re-serializes the answer with `JSON.generate`,
  which reproduces the untrimmed answer byte for byte.
- `listing/1000.json` — the listing answer at start 1000 with rows 909 and
  910 (Amsterdam 1394-05, E109P 1394-06); same trim.
- `charters/56c6cb38-6098-4a6b-bc66-f05d90ad2495/0000.json` — Halen,
  Limburg (BE), P048p nr.1380-01: whole (463 positions, 5 sentences).
- `charters/ae7b30d5-3a71-4d0b-94c6-4a669113e191/0000.json` — E109P
  nr.1394-06 (Amsterdam): whole (186 positions, 4 sentences, no
  coordinates).
- `charters/fe5639b0-e2b1-4d5c-8689-033d20d314df/0000.json` and
  `2000.json` — Henis, Limburg (BE), Q158a nr.1397-01: both answers whole
  (2,533 positions; the sentence 1990–2146 is listed by both pages).

Not held here: the listing pages' other rows, the second listing row of
page 0 (Halen 1381-01) has no charter answer — the crawl test asks for it
and stubs a not-found answer.
