# The Digital Wright fixtures — Syriac manuscripts of the British Library, TEI msDesc

Real upstream files, byte-for-byte (no trims), retrieved **2026-12-23**
from `github.com/srophe/britishLibrary-data` (branch `main`, commit
`3097ba5d18b5666be3eebcdd157e5ee9cb6a6a1a`, 2026-07-27) by
`raw.githubusercontent.com/srophe/britishLibrary-data/main/<path>`. The
tree mirrors the canonical layout the adapter fetches (a sparse checkout
of `data/tei`).

Licence, per record, verbatim: `<licence
target="http://creativecommons.org/licenses/by/3.0/"><p>Distributed under a
Creative Commons Attribution 3.0 Unported License</p></licence>`. The
repository's LICENSE file is GPL-3.0 and covers the application code.

## Delivery grains (the upstream tree at the commit above)

| grain | count | adapter |
|---|---|---|
| manuscript record `data/tei/<n>.xml`, in-file CC BY 3.0 grant | 577 | **document** |
| `data/tei/BL-data.xpr`, the editors' oXygen project file | 1 | skipped by rule (pinned) |
| a TEI file in `data/tei` without an msDesc | 0 | skipped by rule (tested on a copy) |
| a record under any other licence | 0 | unrecognized (loud; tested on a copy) |
| everything outside `data/tei`: the web application (`modules/`, `resources/`, `templates/`, `controller.xql`, `build.xml`, `expath-pkg.xml`, `repo.xml`, `collection.xconf`, `index.html`, `error-page.html`, the install scripts, `.github/`), `README.md`, `LICENSE`, `.gitignore` and two `.DS_Store` files | 41 files | outside the sparse cone, never fetched |

Upstream's own count: 577 records (the repository tree lists 577
`data/tei/*.xml` files; the desk re-census of 2026-12-21 read the same
577): 577 documents + 1 skipped = the 578 files in `data/tei`.

A record is one manuscript (a composite volume carries one `msPart` per
once-separate manuscript, each its own Wright entry). Inside a record the
reader takes every Syriac-script rubric, finalRubric, incipit, explicit,
colophon and quote; the Arabic-, Greek- and Armenian-script quotations and
Wright's `<foreign>` glosses inside his English prose are not taken.

## The records

- `data/tei/1.xml` — London, BL, Add. 12133: two parts (Part1 Exodus,
  Part2 Joshua in Paul of Tella's version), the main hands typed
  `syr-Syre` (Estrangela) and a vocalizing hand `syr-Syrj`; five additions
  quoting Syriac, one with the cataloguer's "(sic)" inside the quotation,
  one quoting a Greek word (not taken) and an English rendering of a
  colophon (not taken); origDate 700–750 and 700–800.
- `data/tei/587.xml` — London, BL, Add. 14715: three parts; the one
  `origPlace` of the sample (`http://syriaca.org/place/360`, the Convent
  of S. Mary Deipara), a Gregorian `when="1257"` beside `AG 1568`, an
  Armenian minor hand (`script="hy"`), msItems with Syriaca.org author
  URIs; taxonomy keywords Hymns, Sacerdotals, Choral Books.
- `data/tei/827.xml` — London, BL, Add. 17175: one rubric, the smallest
  record; Wright's entry DCCCCXXXII; "Collected Lives". Copies of it test
  the licence drift, the no-msDesc file, Garshuni (`ar-Syrc`), a
  description-language tag, and a record quoting nothing.
- `data/tei/1110.xml` — London, BL, Add. 17922: one origin with three
  calendars (`AG 1534`, `AH 619`, `AD 1222—3`); copies drop the Gregorian
  date to test the Seleucid and the Hijri conversions.
- `data/tei/1145.xml` — London, BL, Add. 25876: the Syriac grammars in
  East Syriac (`syr-Syrn`) rubrics and incipits, and an addition quoting
  Turkish in Syriac script (`tr-Syrn`) — taken as `ota-Syrc` (Ottoman Turkish in Syriac script; since 2026-12-24, skipped by rule before).
- `data/tei/BL-data.xpr` — the rejected grain.
