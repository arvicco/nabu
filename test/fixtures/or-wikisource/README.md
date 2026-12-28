# or-wikisource fixtures

Real api.php captures from or.wikisource.org, retrieved 2026-12-28
through the adapter's own fetch (a scratch subclass whose cone was these
titles; never canonical/), stored in the adapter's envelope shape
(`pages/<pageid>.json`: title/pageid/ns/revid/timestamp/wikitext
verbatim + "cone" + "indexes" (each `<pages index>` Index's
title/pageid/revid and stated fields) + "html" (`action=parse&oldid=<revid>`)
and "page_quality" (the ProofreadPage level histogram) on rendered pages).
The "cone" value of each envelope was set to the provenance the full
cone walk gives that page (the narrow fetch records "title").

## Delivery grains upstream serves

- **The main-namespace page** — the document: a whole short work (a
  song, a cautiśā, the Lakṣmī Purāṇa), one long page (Sāraḷā's Ādi
  Parba, 587,000 characters), or one canto or book of a work keyed in
  subpages (`ଓଡ଼ିଆ ଭାଗବତ/୬`, `ଜଗମୋହନ ରାମାୟଣ/୨`). Most are keyed by
  hand straight into the page; six are transclusions of scan pages
  (`<pages index>`), read through the rendering like the rest.
- **The scan page** (`ପୃଷ୍ଠା:<file>/<n>`, namespace 250) — read only
  through the rendering; its proofread level is recorded per document.
- **The scan Index** (`ସୂଚୀ:<file>`, namespace 252) — evidence only (its
  fields ride the envelope).
- Rejected main-namespace grains, each with a specimen here: a work's
  landing page or table of contents (contents — `ଓଡ଼ିଆ ଭାଗବତ`, and the
  `ଚୌପଦୀ ରତ୍ନାକର` stub, a work whose only page is its contents), a scan
  transclusion naming sections the scan pages do not carry, which
  renders no text (empty — `କାନ୍ତ କୋଇଲି`). An uncensused page has no
  specimen file: the test builds one from a real envelope under a title
  outside the census.

## Files

- `pages/7155.json` — Sāraḷā Dāsa, Mahābhārata, Ādi Parba: the opening
  (Gaṇeśa vandanā, the poet's account of himself, the first chapters),
  with the edition's variant apparatus between the verses. TRIMMED: the
  rendering to its first 640 lines, the wikitext to its first 660.
- `pages/1868.json` — Baḷarāma Dāsa, Lakṣmī Purāṇa ("।୧।" numbering).
  TRIMMED: the first 60 rendered lines.
- `pages/74.json` — Jagannātha Dāsa, Bhāgabata, book 6 (chapter heads as
  sections, "॥ ୧" numbering). TRIMMED: the first 90 rendered lines.
- `pages/11624.json` — Acyutānanda Dāsa, Harivaṃśa, part 3 (single-danda
  couplets). TRIMMED: the first 120 rendered lines.
- `pages/10693.json` — Baḷarāma Dāsa, Jagamohana Rāmāyaṇa, Ayodhyā
  Kāṇḍa (one-line couplets closed "॥"; the page keys only one section's
  text under six headings). Whole.
- `pages/3971.json` — Banamālī Dāsa, "ଦୀନବନ୍ଧୁ ଦଇତାରୀ" (two-line stanzas
  closed "।।", the title keyed inside the poem). Whole.
- `pages/5585.json` — Upendra Bhañja, "ମାନ ଉଦ୍ଧାରଣ କର ହେ ତାରଣ" (single
  danda closes). Whole.
- `pages/2547.json` — Bhakta Caraṇa Dāsa, Manabodha Cautiśā: a `<pages
  index>` tag naming scan sections that do not exist, the text keyed by
  hand below it, each couplet's halves parted by a blank line. Whole.
- `pages/8643.json` — Baḷarāma Dāsa, Kānta Koili: a transclusion that
  renders no text (empty). Whole.
- `pages/1301.json` — the Bhāgabata's table of contents (contents). Whole;
  no rendering (a rejected page is never rendered).
- `pages/11190.json` — the Caupadī Ratnākara: its contents only, no text
  keyed (contents). Whole; no rendering.

Trims cut the rendering after its n-th `<br />` and close the open
blocks; nothing inside the kept text is changed.

Re-cut: run the adapter's fetch on a scratch subclass whose CONE titles
are the pages above, into a scratch directory, copy the envelopes, and
trim as listed — or by hand: prop=revisions (rvslots=main), prop=revisions
on each `<pages index>` Index (redirects=1), action=parse with
oldid=<revid> for admitted pages, prop=templates (tlnamespace=250) +
prop=proofread for the levels.
