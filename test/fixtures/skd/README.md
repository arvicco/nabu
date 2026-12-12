# skd fixtures — Rādhākāntadeva, *Śabdakalpadruma* (1822–1858; ed. 1886), Cologne CDSL

Real upstream sample from the **Cologne Digital Sanskrit Lexicon (CDSL)**
XML edition. Every kept record line is **byte-verbatim** upstream data;
only the record SET was trimmed (the frame lines — XML declaration,
DOCTYPE, the Cologne comment, the root element — are kept).
`skdheader.xml` is the verbatim whole member: the licence grant
travels inside the fixture exactly as upstream ships it in the zip.

- **Upstream:** https://www.sanskrit-lexicon.uni-koeln.de/scans/SKDScan/2020/downloads/skdxml.zip
- **Retrieved:** 2026-12-12 (9449676 bytes, sha256 `07e72d779977de25055afea457ae100dd49049390e321dd3ffc8010236bec192`,
  Last-Modified 2026-10-13 — upstream re-cuts the zips in batches; not
  frozen). Members: `xml/skd.xml` (31678665 bytes, sha256
  `c6723959…a95f88`, 42531 H1 records),
  `xml/skd.dtd`, `xml/skdheader.xml`, `xml/skd-meta2.txt`.
- **Licence (`skdheader.xml` `<availability>`, verbatim):**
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
`skd.xml` is the one document — one record per line, one record =
one entry), the zip's apparatus members `skd.dtd`,
`skdheader.xml` and `skd-meta2.txt` (REJECTED by rule: DTD,
licence/bibliographic header, coding manual — `skdheader.xml` is
pinned here as the specimen, and the adapter test asserts it is counted
skipped-by-rule), the web-display zip `skdweb1.zip`, the page-scan
PDFs, and csl-orig's raw `v02/skd/skd.txt` (a pre-XML edit
markup; not fetched).

## Kept records (upstream lines 5, 63, 7592, 38692 of `skd.xml`)

- L1 `a` — the letter a: the whole body in `<s>` SLP1 broken by `<lb/>` print lines, a quoted verse in typographic quotes
- L59 `akāraṇaṃ` — a `<chg>` correction INSIDE an `<s>` (`cArpitaM kamma` → `cArpitaM karmma`: the corrected text must render)
- L7588 `kāśmīraḥ` — `<mark n="P"/>` section mark (apparatus, skipped), a tantra quotation
- L38367 `sarvvatobhadraḥ` — the AWKWARD one: 4 KB with a `<C n="…"/>` table (the citrakāvya grid; column marks skipped, the cells kept as text)

## Recipe

`unzip skdxml.zip`, then keep lines 1–4 (the frame), the record lines
named above (by `<L>`), and the closing `</skd>` line, unchanged.
