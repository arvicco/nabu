# vcp fixtures — Tārānātha Tarkavācaspati, *Vācaspatyam* (1873–1884), Cologne CDSL

Real upstream sample from the **Cologne Digital Sanskrit Lexicon (CDSL)**
XML edition. Every kept record line is **byte-verbatim** upstream data;
only the record SET was trimmed (the frame lines — XML declaration,
DOCTYPE, the Cologne comment, the root element — are kept).
`vcpheader.xml` is the verbatim whole member: the licence grant
travels inside the fixture exactly as upstream ships it in the zip.

- **Upstream:** https://www.sanskrit-lexicon.uni-koeln.de/scans/VCPScan/2020/downloads/vcpxml.zip
- **Retrieved:** 2026-12-12 (10957800 bytes, sha256 `6c3ac2a3da8042d064ad65a9fcb55254bc7e55312a6d295b9ca0fad05875bc18`,
  Last-Modified 2026-10-13 — upstream re-cuts the zips in batches; not
  frozen). Members: `xml/vcp.xml` (34849632 bytes, sha256
  `5f0a8f54…27963d`, 50135 H1 records),
  `xml/vcp.dtd`, `xml/vcpheader.xml`, `xml/vcp-meta2.txt`.
- **Licence (`vcpheader.xml` `<availability>`, verbatim):**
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
`vcp.xml` is the one document — one record per line, one record =
one entry), the zip's apparatus members `vcp.dtd`,
`vcpheader.xml` and `vcp-meta2.txt` (REJECTED by rule: DTD,
licence/bibliographic header, coding manual — `vcpheader.xml` is
pinned here as the specimen, and the adapter test asserts it is counted
skipped-by-rule), the web-display zip `vcpweb1.zip`, the page-scan
PDFs, and csl-orig's raw `v02/vcp/vcp.txt` (a pre-XML edit
markup; not fetched).

## Kept records (upstream lines 5, 437, 6356 of `vcp.xml`)

- L1 `a` — the letter a, gender abbreviated in the Sanskrit (`pu0`), a quoted verse
- L427 `agredidhiṣu` — the AWKWARD one: a `<chg>` correction of the headword echo itself INSIDE the first `<s>` (`agredizizu` → `agrediDizu`)
- L6211 `ahvala` — the last entry of the a-volume, numbered senses and the volume colophon

## Recipe

`unzip vcpxml.zip`, then keep lines 1–4 (the frame), the record lines
named above (by `<L>`), and the closing `</vcp>` line, unchanged.
