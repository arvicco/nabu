# tanzil fixture

A trimmed real sample of the Tanzil Quran Text (Uthmani, version 1.1; Tanzil
Project, tanzil.net) — the whole Quran in the Uthmani orthography, fully
vocalized with its Quranic annotation signs.

- **File**: `quran-uthmani.xml`, retrieved 2026-11-28 from
  <https://tanzil.net/pub/download/index.php?quranType=uthmani&outType=xml&agree=true>
  (HTTP 200, `Content-Type: application/octet-stream; charset=utf-8`,
  `Content-Disposition: attachment; filename=quran-uthmani.xml`, no
  Last-Modified, no ETag; 1,516,178 bytes, UTF-8, LF).
- **Byte stability**: two GETs a few minutes apart returned identical bytes
  (full-file sha256
  `203f0f1bf3158b1e5be4ab9f8f6870e570aab6d9a626fe6192a70b75d4afe0fd`). The
  notice's copyright line reads "Copyright (C) 2007-2026" — the current
  year, for a text version (1.1) that is older, so evidently generated at
  download — so the whole-file sha is not a stable pin across years.
- **Text sha256** (the adapter's `TEXT_SHA256` pin — the bytes from
  `<quran>` to the end of the file, the text itself):
  `6fb1ae4c25439a9541ae3bab662d4522faed6b48116d0322dd90d06432758891`

## The terms (verbatim, the file's own header)

```
# PLEASE DO NOT REMOVE OR CHANGE THIS COPYRIGHT BLOCK
#====================================================================
#
#  Tanzil Quran Text (Uthmani, Version 1.1)
#  Copyright (C) 2007-2026 Tanzil Project
#  License: Creative Commons Attribution 3.0
#
#  This copy of the Quran text is carefully produced, highly 
#  verified and continuously monitored by a group of specialists 
#  at Tanzil Project.
#
#  TERMS OF USE:
#
#  - Permission is granted to copy and distribute verbatim copies 
#    of this text, but CHANGING IT IS NOT ALLOWED.
#
#  - This Quran text can be used in any website or application, 
#    provided that its source (Tanzil Project) is clearly indicated, 
#    and a link is made to tanzil.net to enable users to keep
#    track of changes.
#
#  - This copyright notice shall be included in all verbatim copies 
#    of the text, and shall be reproduced appropriately in all files 
#    derived from or containing substantial portion of this text.
#
#  Please check updates at: http://tanzil.net/updates/
#
#====================================================================
```

The fixture keeps this block byte-for-byte (trailing spaces included), as
the terms require of every verbatim copy.

## Delivery grains

The download page builds one file per text type × output format: quranType
`uthmani`, `uthmani-min`, `simple`, `simple-plain`, `simple-min`,
`simple-clean`; outType `xml`, `txt`, `txt-2`, `sql`; beside them the
`quran-data.xml` metadata and the translations (non-commercial terms).

- ACCEPTED: `uthmani` × `xml`, the one file the adapter fetches.
- Not fetched: the other text types (reductions of the same text — marks
  stripped, orthography simplified), the other formats (restatements of the
  same text), the metadata (its sura table is already in-tree as
  `QuranicCorpusSuras`), the translations (out of scope). None is a grain of
  the fetched file, so none can appear in the workdir; anything beside the
  one file is counted unrecognized.
- Inside the file: `<sura index name>` → document; `<aya index text>` →
  passage; the `bismillah` attribute (the basmala heading the first verse of
  112 suras — every sura but 1, where it is verse 1, and 9, which has none)
  → that passage's `bismillah` annotation, verbatim.

## Trim

Lines 1–34 (XML declaration, the copyright comment, `<quran>`), then every
line of suras 1 (al-Fātiḥa, 7 ayat, no bismillah attribute), 97 (al-Qadr, 5
ayat — its bismillah one of the two written with a shadda on the ba) and
112 (al-Ikhlāṣ, 4 ayat), then `</quran>`. Recipe: keep the header lines and
the `<sura>`…`</sura>` blocks whose `index` is 1, 97 or 112, byte-for-byte.
3,151 bytes, 16 ayat.

## Census (the whole file, 2026-11-28)

- 114 suras, 6,236 ayat; every sura runs 1..N, N equal to the Tanzil
  metadata's count; 112 bismillah attributes, all on aya 1.
- No XML entities in the file; the parser's attribute values equal the raw
  attribute bytes for all 6,236 ayat; no leading/trailing whitespace.
- **NFC would alter 5,748 of the 6,236 verse texts** (shadda written before
  its vowel, which NFC reorders by combining class) — the reason this
  source is on `Normalize::NFC_EXEMPT_SOURCES` and stored byte-verbatim. In
  the fixture 15 of 16 do (112:3 has no shadda).
- Expected first sync: 114 documents / 6,236 passages, 0 skipped, 0
  unrecognized.
