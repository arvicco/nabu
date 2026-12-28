# newar-wikisource fixtures

Retrieved 2026-12-27 from Multilingual Wikisource (https://wikisource.org/w/api.php)
and Wikimedia Commons (https://commons.wikimedia.org/w/api.php), by the adapter's
own fetch (`NewarWikisource#fetch`) over a narrowed cone: the category listing
cut to the eight members below, and each Index's Page: pages read by title
instead of the whole-Index listing. Five api.php requests at the 5 s pace.
The envelopes are the adapter's on-disk shape; every wikitext is a whole
revision, verbatim (the revid rides each envelope).

Licence: transcriptions "Creative Commons Attribution-Share Alike 4.0" (the
site's rightsinfo); the manuscript scans PD-old on Commons.

## Delivery grains upstream serves

`Category:Nepal bhasa` (112 members on 2026-12-27):

- **Index: pages** (ns 106, 87): one per scanned manuscript. ACCEPTED: the
  Index is the document. Its text lives in its **Page: pages** (ns 104,
  `<file>/<n>`, 2,707 in all), read under the Index; only levels 3–4
  (proofread, validated) mint passages. The Index's Commons file page rides
  the envelope (date, source collection, licence tag, description).
- **Main-namespace pages** (2): Vṛddhilakṣmī's romanized poems. ACCEPTED as
  documents of their own (one passage per verse line).
- **Page: pages filed in the category directly** (22): skipped by rule
  (`page_member`), read through their Index.
- **The Wikisource: portal** (1, the Nepal Bhasa main page): skipped by rule.
- Index rules: the mis-titled duplicate `Index:File:AN 113 Bhajan 84.pdf`
  (`malformed_index`); an Index with no proofread page carrying text
  (`no_proofread_text`, 51 on 2026-12-27).

## The fixture

- `members.json`: the category listing, cut to: the portal (379676), the
  Page member `Page:AN-PM-13.pdf/1` (379683), the Indexes AN-PM-46
  Svasthānī (384550), AN 89 Pañcarakṣā (442300), AN 90 Aṣṭamīvrata (442302),
  AN 107 Bhajan (455774), `Index:File:AN 113 Bhajan 84.pdf` (457898), and the
  poem Ka Kha Yā Mye (441790).
- `indexes/384550.json`: Svasthānī pages 1 (level 3, with an "अनुवाद"
  Nepali translation below), 65 (level 1) and 100 (level 2, empty). Commons:
  17th century.
- `indexes/442302.json`: Aṣṭamīvrata pages 1 (a Nepali translation after a
  blank line) and 171 (the colophon "संवत् ९४०", NS 940 = 1819/20, and a
  Nepali translation). Commons: 17th century.
- `indexes/442300.json`: Pañcarakṣā page 3 (Sanskrit dhāraṇīs, level 3).
- `indexes/455774.json`: AN 107 Bhajan, no Page: pages (`no_proofread_text`).
- `indexes/457898.json`: the mis-titled duplicate Index (`malformed_index`).
- `poems/441790.json`: Ka Kha Yā Mye, header year 1740.

The portal and the Page member are specimens by their listing rows only: the
adapter classifies them by namespace and never reads their text.

## Re-cut recipe

Run the adapter's fetch with `category_members` returning the eight rows
above and `index_pages` reading `Page:<file>/<n>` for the page numbers above
(one `prop=revisions|proofread&titles=…` query per Index), then drop the
fetch-state file.
