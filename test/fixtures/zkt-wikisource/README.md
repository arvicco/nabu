# zkt-wikisource fixtures

Real api.php captures from Multilingual Wikisource (wikisource.org),
retrieved 2026-12-26, in the adapter's own envelope shape
(`pages/<pageid>.json`: the verbatim revision — title, pageid, ns,
revid, timestamp, wikitext — plus "cone"). The pages are hand-keyed
wikitext with nothing transcluded, so no rendering is stored.

Delivery grains upstream serves for Category:Khitan small script (8
members, read on the API 2026-12-26): the main-namespace text page only
— one inscription per page, every column a {{KhitanSmall}} template.
The category has no member in another namespace and no landing or
contents page; Category:Khitan large script, Jurchen and Tangut have no
members. There is no rejected grain to pin; an uncensused page is
tested by renaming a fixture page in a temporary tree.

Admitted (6 of the 8 the census admits, all whole):

- `pages/287389.json` — 大金皇弟都統經略郎君行記 (the Langjun stele,
  1134): six Khitan columns, the seal-script Chinese heading and the
  Chinese text.
- `pages/288001.json` — Kaesong mirror inscription (seven columns, no
  column comments).
- `pages/327698.json` — Epitaph for Empress Xuanyi (1101): the cover
  inscription and 30 columns.
- `pages/327877.json` — Epitaph for Grand Preceptor Shilu (1100): the
  stele head and 13 columns, with lost (□) and damaged (⊠) glyphs.
- `pages/327889.json` — Khitan inscription A on the White Pagoda.
- `pages/327890.json` — Khitan inscription B on the White Pagoda (1173).

Not pinned (the two longest pages, same shape as Xuanyi): Epitaph for
Xiao Hudujin (pageid 324632, 39 columns) and Epitaph for Yelü Dilie
(327054, 41 columns and a Chinese cover title).

Refresh: run the adapter's fetch into an empty directory and copy the
envelopes named above.
