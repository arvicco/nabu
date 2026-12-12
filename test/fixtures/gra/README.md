# gra fixtures — Grassmann, *Wörterbuch zum Rig-Veda* (1873–1875), Cologne CDSL

Real upstream sample from the **Cologne Digital Sanskrit Lexicon (CDSL)**
XML edition. Every kept record line is **byte-verbatim** upstream data;
only the record SET was trimmed (the frame lines — XML declaration,
DOCTYPE, the Cologne comment, the root element — are kept).
`graheader.xml` is the verbatim whole member: the licence grant
travels inside the fixture exactly as upstream ships it in the zip.

- **Upstream:** https://www.sanskrit-lexicon.uni-koeln.de/scans/GRAScan/2020/downloads/graxml.zip
- **Retrieved:** 2026-12-12 (2205690 bytes, sha256 `04902d8756dfea2e42f5584fa16dcd9cc7f1b03e80e32126bb8950f09491b4d5`,
  Last-Modified 2026-10-13 — upstream re-cuts the zips in batches; not
  frozen). Members: `xml/gra.xml` (8126226 bytes, sha256
  `9b3a6e3e…82d075`, 12785 H1 records),
  `xml/gra.dtd`, `xml/graheader.xml`, `xml/gra-meta2.txt`.
- **Licence (`graheader.xml` `<availability>`, verbatim):**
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
`gra.xml` is the one document — one record per line, one record =
one entry), the zip's apparatus members `gra.dtd`,
`graheader.xml` and `gra-meta2.txt` (REJECTED by rule: DTD,
licence/bibliographic header, coding manual — `graheader.xml` is
pinned here as the specimen, and the adapter test asserts it is counted
skipped-by-rule), the web-display zip `graweb1.zip`, the page-scan
PDFs, and csl-orig's raw `v02/gra/gra.txt` (a pre-XML edit
markup; not fetched).

## Kept records (upstream lines 5, 864, 3000, 3001, 12470 of `gra.xml`)

- L1 `a` (homonym 1) — the demonstrative stem, `<per>` markup
- L812 `abhiśvasa` — the AWKWARD one: a whole-record deletion (`<chg type="del">` around the entire body) — a withdrawn record, mints NO entry
- L2808 `kṣīra` — `<div n="TS">` termination divisions listing forms with ṚV links `{164,7}`, `{779,32}`, `{913,16}` (→ 1.164.7, 9.67.32, 10.87.16)
- L2809 `kṣīra-pāka` — a one-link compound
- L12384 `tu` — the gloss inside `<div n="P">`, a Vālakhilya link `{1020,4}` (→ 8.51.4), `<info vn>`

## Recipe

`unzip graxml.zip`, then keep lines 1–4 (the frame), the record lines
named above (by `<L>`), and the closing `</gra>` line, unchanged.
