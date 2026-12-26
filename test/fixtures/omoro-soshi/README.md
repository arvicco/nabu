# omoro-soshi fixtures

Real api.php captures from Multilingual Wikisource (wikisource.org),
retrieved 2026-12-26, in the adapter's own envelope shape
(`pages/<pageid>.json`: the verbatim revision — title, pageid, ns,
revid, timestamp, wikitext — plus "cone"). The pages are hand-keyed
wikitext with nothing transcluded, so no rendering is stored.

Delivery grains upstream serves under the prefix おもろさうし (23
main-namespace pages, read on the API 2026-12-26): the index page (the
contents list of the 22 books with their dates and links to the
University of the Ryukyus scans of the Nakayoshi copy) and the book page
(22, 第一 … 第廿二, one book each). The adapter takes the book page;
the index is the rejected grain, pinned below.

Admitted (5 of the 22 book pages):

- `pages/126280.json` — 第一. TRIMMED: the header, the title line and
  songs 1-1 to 1-3 (wikitext lines 0–35).
- `pages/233119.json` — 第九. TRIMMED: the header, the title line and
  songs 9-476, 9-477 with their ＊ dance notation (lines 0–32).
- `pages/233142.json` — 第十三. TRIMMED: the header and title line
  (lines 0–13), songs 13-761 and 13-762 with their dated <small> notes —
  13-762 keyed with its reading paragraph only (lines 120–143) — and
  13-816, 13-817, 13-819, where number 818 is absent upstream (lines
  512–532).
- `pages/233155.json` — 第十七. TRIMMED: the header and title line
  (lines 0–13), song 17-1248, the headings 雪月朔日巳之刻に and 番外 and
  the unnumbered song after them (lines 528–542).
- `pages/233210.json` — 第廿二 (whole): the occasion headings, 47 songs,
  the 1710 colophon and its table of officials.

Rejected:

- `pages/126279.json` — おもろさうし, the index page (a censused
  exclusion).

Trims cut the wikitext at line boundaries (whole lines kept, the closing
category and </div> lines re-attached); the page classes are unchanged.
Refresh: run the adapter's fetch into an empty directory and re-cut as
above.
