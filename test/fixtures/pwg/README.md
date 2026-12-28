# pwg fixtures — Böhtlingk and Roth, *Sanskrit-Wörterbuch* (1855–1875), Cologne CDSL

Real upstream sample from the **Cologne Digital Sanskrit Lexicon (CDSL)**
XML edition. Every kept record line is **byte-verbatim** upstream data;
only the record SET was trimmed (the frame lines — XML declaration,
DOCTYPE, the Cologne comment, the root element — are kept).
`pwgheader.xml` is the verbatim whole member: the licence grant
travels inside the fixture exactly as upstream ships it in the zip.

- **Upstream:** https://www.sanskrit-lexicon.uni-koeln.de/scans/PWGScan/2020/downloads/pwgxml.zip
- **Retrieved:** 2026-12-12 (17060707 bytes, sha256 `ace58da0c96f8ed6124924a69ec6c47bdca4f591453d7f3c3ad2596cc0f53525`,
  Last-Modified 2026-10-13 — upstream re-cuts the zips in batches; not
  frozen). Members: `xml/pwg.xml` (65059923 bytes, sha256
  `7e8053b1…e43f9f`, 123366 H1 records),
  `xml/pwg.dtd`, `xml/pwgheader.xml`, `xml/pwg-meta2.txt`.
- **Licence (`pwgheader.xml` `<availability>`, verbatim):**
  "Copyright © 2014 The Sanskrit Library and Thomas Malten" / "All rights
  reserved other than those granted under the Creative Commons Attribution
  Non-Commercial Share Alike license available in full at
  //creativecommons.org/licenses/by-nc-sa/3.0/legalcode , and summarized at
  //creativecommons.org/licenses/by-nc-sa/3.0/ . Permission is granted to
  build upon this work non-commercially, as long as credit is explicitly
  acknowledged exactly as described herein, and derivative work is
  distributed under the same license." → CC BY-NC-SA 3.0, license_class `nc`
  (the class of the held `mw`).
- **Attribution:** The Sanskrit Library and Thomas Malten; Cologne
  Digital Sanskrit Lexicon (CDSL), sanskrit-lexicon.uni-koeln.de.

## Delivery grains

Upstream serves, per dictionary: the XML zip (TAKEN; inside it
`pwg.xml` is the one document — one record per line, one record =
one entry), the zip's apparatus members `pwg.dtd`,
`pwgheader.xml` and `pwg-meta2.txt` (REJECTED by rule: DTD,
licence/bibliographic header, coding manual — `pwgheader.xml` is
pinned here as the specimen, and the adapter test asserts it is counted
skipped-by-rule), the web-display zip `pwgweb1.zip`, the page-scan
PDFs, and csl-orig's raw `v02/pwg/pwg.txt` (a pre-XML edit
markup; not fetched).

## Kept records (upstream lines 5, 29, 1039, 6079, 6080, 65795 of `pwg.xml`)

- L1 `a` (homonym 1) — the interjection: `<hom>`, `<is>` (IAST Sanskrit), `<ls>P. 1,1,14</ls>` (Pāṇini, an unmapped siglum)
- L25 `aṃśumatī` — content-bearing `<div n="1">` senses, a ṚV range `ṚV. 8,96,13—<ls n="ṚV. 8,96,">15</ls>`, `<bot>`
- L1035 `ajma` — the AWKWARD one: accented SLP1 inside `<s>` (`ajme^zu vA\jina^m` — `^` is not transcoded, as in MW), `<gk>` Greek comparandum, six `<ls n="ṚV.">` @n-restored citations

- L6075 `arh` — added 2026-12-27: a verb whose pre-division paragraph is grammar, forms and citations (its one italic, `<i>ehren</i>`, stands after them); the gloss is the italic of sense 1〉
- L6076 `arha` — added 2026-12-27: sense 1〉 is grammar only (`<lex>adj.</lex> <lex>f.</lex> <s>A</s>; am Ende eines <ab>comp.</ab>`); the meaning is the italic of 1〉a〉
- L65237 `arhant` — added 2026-12-27: a supplement record that only cites (`1〉c〉 <s>arhattama</s> <ls>…</ls>`) — no gloss

## Recipe

`unzip pwgxml.zip`, then keep lines 1–4 (the frame), the record lines
named above (by `<L>`), and the closing `</pwg>` line, unchanged.
