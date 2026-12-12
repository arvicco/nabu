# bhsd fixtures — Edgerton, *Buddhist Hybrid Sanskrit Dictionary* (1953), Cologne CDSL

Real upstream sample from the **Cologne Digital Sanskrit Lexicon (CDSL)**
XML edition. Every kept record line is **byte-verbatim** upstream data;
only the record SET was trimmed (the frame lines — XML declaration,
DOCTYPE, the Cologne comment, the root element — are kept).
`bhsheader.xml` is the verbatim whole member: the licence grant
travels inside the fixture exactly as upstream ships it in the zip.

- **Upstream:** https://www.sanskrit-lexicon.uni-koeln.de/scans/BHSScan/2020/downloads/bhsxml.zip
- **Retrieved:** 2026-12-12 (2608101 bytes, sha256 `ac5fb734f7105c85da9dc4453e704b40b41e3cef0fbcc9bcb69c117ada40f25f`,
  Last-Modified 2026-10-13 — upstream re-cuts the zips in batches; not
  frozen). Members: `xml/bhs.xml` (9813307 bytes, sha256
  `54bd1a12…ace916`, 17839 H1 records),
  `xml/bhs.dtd`, `xml/bhsheader.xml`, `xml/bhs-meta2.txt`.
- **Licence (`bhsheader.xml` `<availability>`, verbatim):**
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
`bhs.xml` is the one document — one record per line, one record =
one entry), the zip's apparatus members `bhs.dtd`,
`bhsheader.xml` and `bhs-meta2.txt` (REJECTED by rule: DTD,
licence/bibliographic header, coding manual — `bhsheader.xml` is
pinned here as the specimen, and the adapter test asserts it is counted
skipped-by-rule), the web-display zip `bhsweb1.zip`, the page-scan
PDFs, and csl-orig's raw `v02/bhs/bhs.txt` (a pre-XML edit
markup; not fetched).

## Kept records (upstream lines 5, 6, 7, 7722, 7723 of `bhs.xml`)

- L1 `a-, an-` — the negative prefix: a long entry, every citation an `<ls>` siglum + `<span class='ls'>` locus pair, `<lang>` comparison labels
- L2 `aṃśa` (homonym 1) — `<hom>` in the key block, `<lex>` gender label, a parenthetical Pali comparison before the gloss
- L3 `aṃśa-dhātrī` — a bracketed cross-reference stub (`[… see aṃsa-]`), no citation
- L7705 `Dharma` (key2 `1 Darma`) — the homonym number inside key2, a proper-name entry
- L7706 `dharma` — the AWKWARD one: 5.7 KB, `<chg>` spelling correction (old `specilized` → new `specialized`), print page markers `[Page276-b]` inside the text, bare `<span class='ls'>` loci with no siglum before them (kept as text, never minted), `<ms>`, `<ab>`

## Recipe

`unzip bhsxml.zip`, then keep lines 1–4 (the frame), the record lines
named above (by `<L>`), and the closing `</bhs>` line, unchanged.
