# ap90 fixtures — Apte, *The Practical Sanskrit-English Dictionary* (1890), Cologne CDSL

Real upstream sample from the **Cologne Digital Sanskrit Lexicon (CDSL)**
XML edition. Every kept record line is **byte-verbatim** upstream data;
only the record SET was trimmed (the frame lines — XML declaration,
DOCTYPE, the Cologne comment, the root element — are kept).
`ap90header.xml` is the verbatim whole member: the licence grant
travels inside the fixture exactly as upstream ships it in the zip.

- **Upstream:** https://www.sanskrit-lexicon.uni-koeln.de/scans/AP90Scan/2020/downloads/ap90xml.zip
- **Retrieved:** 2026-12-12 (4310554 bytes, sha256 `08b9756c009b4a638727c4767279034036463829d420a3bc56826ae84e4bf26f`,
  Last-Modified 2026-10-13 — upstream re-cuts the zips in batches; not
  frozen). Members: `xml/ap90.xml` (17226216 bytes, sha256
  `a77f71d0…11439c`, 34882 H1 records),
  `xml/ap90.dtd`, `xml/ap90header.xml`, `xml/ap90-meta2.txt`.
- **Licence (`ap90header.xml` `<availability>`, verbatim):**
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
`ap90.xml` is the one document — one record per line, one record =
one entry), the zip's apparatus members `ap90.dtd`,
`ap90header.xml` and `ap90-meta2.txt` (REJECTED by rule: DTD,
licence/bibliographic header, coding manual — `ap90header.xml` is
pinned here as the specimen, and the adapter test asserts it is counted
skipped-by-rule), the web-display zip `ap90web1.zip`, the page-scan
PDFs, and csl-orig's raw `v02/ap90/ap90.txt` (a pre-XML edit
markup; not fetched).

## Kept records (upstream lines 1000, 1001, 1002, 1490 of `ap90.xml`)

- L902 `adha` — two spellings in key2 (`aDa, aDA`), `<i><ab>ind.</ab></i>` italic grammar label
- L902.1 `adhā` — a FRACTIONAL L id: Cologne's alternate-spelling record, the same body under its own key
- L903 `adhana` — empty `<div n="1"/>` sense breaks before bold sense numbers, a leading `[…]` etymology bracket, `<lbinfo>`
- L1342 `anābhayin` — the AWKWARD one: a page break printed `(<ab n="Page 0062-a">pb</ab>)` mid-gloss, `<br/>`, and `<ls>Rv. 8. 2. 1.</ls>` (resolved onto the held Ṛgveda)

## Recipe

`unzip ap90xml.zip`, then keep lines 1–4 (the frame), the record lines
named above (by `<L>`), and the closing `</ap90>` line, unchanged.
