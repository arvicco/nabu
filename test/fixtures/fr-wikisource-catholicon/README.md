# fr-wikisource-catholicon fixtures

Lagadeuc's Catholicon (1499) in Le Men's edition (1867) on French
Wikisource, scan Index `Livre:Lagadeuc - Catholicon, 1867.djvu`
(https://fr.wikisource.org/wiki/Livre:Lagadeuc_-_Catholicon,_1867.djvu).
Retrieved 2026-12-24 through https://fr.wikisource.org/w/api.php.

## Delivery grains upstream serves

- **The scan page** (Page: namespace, ns 104) — ACCEPTED: one document
  per body page (scan pages 23–247) at any proofreading level that holds
  text (1 not proofread, 2 problematic, 3 proofread, 4 validated) that
  starts at least one entry; entries from a page below 3 carry
  `text_nature`. Specimen of a not-proofread page: `pages/75.json`
  (level 1).
- **Body pages without text** (level 0) — skipped by rule; none in the
  body today (the tests set a held page to 0).
- **Admitted pages that start no entry** (the Latin prologue) — skipped
  by rule. Specimen: `pages/23.json`.
- **Pages outside the body** (1–22 front matter, 248–270 colophon,
  errata, blanks) — listed in `index.json`, never read; counted.
- **The main-namespace transclusion** (`Catholicon (Lagadec)/1867`,
  `…/Texte entier`) — REJECTED: it is the same Page: text rendered whole;
  never fetched.

## Files

- `index.json` — the adapter's own shape around the real
  `generator=proofreadpagesinindex&prop=proofread|info` listing: all 270
  pages with pageid, lastrevid and level, untrimmed.
- `pages/<n>.json` — the adapter's envelope around the real
  `prop=revisions` capture (content|ids|timestamp), wikitext
  byte-verbatim, untrimmed: 23 (prologue, proofread), 26 (the first entry
  page, validated — the incipit rubric and the letter heading A), 50 and
  51 (proofread entry pages), 75 (not proofread — read, its entries marked).

Re-cut: the same two API calls for the listed pages.
