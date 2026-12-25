# en-wikisource-macbain fixtures

MacBain, An Etymological Dictionary of the Gaelic Language (2nd ed.,
1911) on English Wikisource, scan Index `Index:Alexander Macbain - An
Etymological Dictionary of the Gaelic Language.djvu`
(https://en.wikisource.org/wiki/Index:Alexander_Macbain_-_An_Etymological_Dictionary_of_the_Gaelic_Language.djvu).
Retrieved 2026-12-24 through https://en.wikisource.org/w/api.php.

## Delivery grains upstream serves

- **The scan page** (Page: namespace, ns 104) — ACCEPTED: one document
  per body page (scan pages 69–460: A–U and the supplementary words) at
  any proofreading level that holds text (1–4) that starts at least one
  entry; entries from a page below 3 carry `text_nature`. Specimen of a
  not-proofread page: `pages/203.json` (level 1).
- **Body pages without text** (level 0; none in the body today, the
  tests set a held page to 0) — skipped by rule.
- **Pages outside the body** (1–68 prefaces, abbreviations, the Outlines
  of Gaelic Etymology; 461–494 the name lists, blanks) — listed in
  `index.json`, never read; counted.
- **The 30 main-namespace pages** (`An Etymological Dictionary of the
  Gaelic Language/A` … `/U` and the front and back matter) — REJECTED:
  they transclude the same Page: text by section; never fetched.

## Files

- `index.json` — the adapter's own shape around the real
  `generator=proofreadpagesinindex&prop=proofread|info` listing: all 494
  pages with pageid, lastrevid and level, untrimmed.
- `pages/<n>.json` — the adapter's envelope around the real
  `prop=revisions` capture (content|ids|timestamp), wikitext
  byte-verbatim, untrimmed: 69 (the first page of A, with the title
  block), 123 and 124 (proofread → validated; "buadhghallan" runs across
  the break), 203 (not proofread — read, its entries marked), 459 (the
  supplementary words).

Re-cut: the same two API calls for the listed pages.
