# pw fixtures — Böhtlingk, *Sanskrit-Wörterbuch in kürzerer Fassung* (1879–1889), Cologne CDSL

Real upstream sample from the **Cologne Digital Sanskrit Lexicon (CDSL)**
XML edition. Every kept record line is **byte-verbatim** upstream data;
only the record SET was trimmed (the frame lines — XML declaration,
DOCTYPE, the Cologne comment, the root element — are kept).
`pwheader.xml` is the verbatim whole member: the licence grant
travels inside the fixture exactly as upstream ships it in the zip.

- **Upstream:** https://www.sanskrit-lexicon.uni-koeln.de/scans/PWScan/2020/downloads/pwxml.zip
- **Retrieved:** 2026-12-12 (8348868 bytes, sha256 `dd699fa4fa3a139905f3e334c0bc41ca80c10f03ea250a6acededc28fd29682f`,
  Last-Modified 2026-10-13 — upstream re-cuts the zips in batches; not
  frozen). Members: `xml/pw.xml` (46508746 bytes, sha256
  `ca643476…6a704b`, 170556 H1 records),
  `xml/pw.dtd`, `xml/pwheader.xml`, `xml/pw-meta2.txt`.
- **Licence (`pwheader.xml` `<availability>`, verbatim):**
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
`pw.xml` is the one document — one record per line, one record =
one entry), the zip's apparatus members `pw.dtd`,
`pwheader.xml` and `pw-meta2.txt` (REJECTED by rule: DTD,
licence/bibliographic header, coding manual — `pwheader.xml` is
pinned here as the specimen, and the adapter test asserts it is counted
skipped-by-rule), the web-display zip `pwweb1.zip`, the page-scan
PDFs, and csl-orig's raw `v02/pw/pw.txt` (a pre-XML edit
markup; not fetched).

## Kept records (upstream lines 5, 8, 10490, 10498, 94843 of `pw.xml`)

- L1 `a` (homonym 1) — the pronominal stem: a long `<s>` paradigm list, `<i>` glosses
- L3 `a` (homonym 3, key2 `*a`) — the starred key2 (PW's mark for a word known only from lexicographers), a one-label entry
- L9864 `arha` — added 2026-12-27: the gloss case — the first sense division holds only its number and grammar labels (`— 1〉 <lex>Adj.</lex> (<lex>f.</lex> <s>A</s>)`); the German meaning is the italic of sense 1〉a〉
- L9872 `arhant` — added 2026-12-27: the same shape (`— 1〉 <lex>Adj.</lex>`, then `a〉 <i>verdienend …</i>`)
- L88557 `me` — the AWKWARD one: a `<chg>` correction INSIDE an `<ls>` (`<old>PISHEL .</old><new>PISCHEL</new>` — the citation label must carry the new text only), `√` root sign, `ṚV. 5,12,3`

## Recipe

`unzip pwxml.zip`, then keep lines 1–4 (the frame), the record lines
named above (by `<L>`), and the closing `</pw>` line, unchanged.
