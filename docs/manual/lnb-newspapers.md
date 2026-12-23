# Baltic German newspapers (National Library of Latvia) — acquiring the plain-text archives (manual drop)

Where from: the National Library of Latvia, on request (dh@lnb.lv); the titles' dataset records are https://dom.lndb.lv/data/obj/1062448, https://dom.lndb.lv/data/obj/1722906, https://dom.lndb.lv/data/obj/1722933, https://dom.lndb.lv/data/obj/1723129.html, https://dom.lndb.lv/data/obj/1723137

The National Library of Latvia (Latvijas Nacionālā bibliotēka) has
digitized the German-language press of Riga and Libau (Liepāja). Its
corpora are searchable on dati.lnb.lv but not downloadable there; the
plain-text archives are sent free of charge on request, one zip per
title, normally within two weeks, as a download link (the METS/ALTO page
files and the PDFs only in joint projects or for a fee). This library
reads five titles:

| title | years | archive | dataset record |
|---|---|---|---|
| Rigasche Zeitung | 1802–1919 | `rzei_1802_1919.zip` | https://dom.lndb.lv/data/obj/1062448 |
| Düna-Zeitung | 1887–1909 | `duze_1887_1909.zip` | https://dom.lndb.lv/data/obj/1722906 |
| Libausche Zeitung | 1858–1939 | `lzpo_1858_1939.zip` | https://dom.lndb.lv/data/obj/1722933 |
| Rigasche Rundschau | 1895–1939 | `riru_1895_1939.zip` | https://dom.lndb.lv/data/obj/1723129.html |
| Illustrierte Beilage der Rigaschen Rundschau | 1901–1914 | `rirt_1901_1914.zip` | https://dom.lndb.lv/data/obj/1723137 |

Terms (the library's letter of 2026-12-21): the newspapers are in the
public domain; acknowledge the National Library of Latvia, cite the
dataset records above, and tell the library of publications that use
the texts.

## The drop, step by step

1. Ask the National Library of Latvia (dh@lnb.lv) for the plain-text
   archives of the five titles: Rigasche Zeitung, Düna-Zeitung,
   Libausche Zeitung, Rigasche Rundschau and its illustrated supplement
   (sent free of charge within about two weeks, as a download link).
2. Download the five zips and drop them as received — do not unpack or
   rename them. The set received 2026-12-22:

   | archive | bytes | members | sha256 |
   |---|---|---|---|
   | `rzei_1802_1919.zip` | 874,192,081 | 345,217 | `6b52dd67c3aec465c97daa40361615ccac18d566a4634524cac529af8d26efa6` |
   | `duze_1887_1909.zip` | 451,934,181 | 117,024 | `aefcbf9b78cfea80885fc1c68293c26bdc190c5958c608e80f709f581e3a3ae6` |
   | `lzpo_1858_1939.zip` | 590,204,359 | 215,871 | `488d127d68d5c585fe0b790c5aa39bf59f9199e9b705d7b7455ea4f27876daf0` |
   | `riru_1895_1939.zip` | 1,070,358,453 | 517,781 | `bc71f904f61a5a596732e8453948a73353141f859d5142e987845877e91af728` |
   | `rirt_1901_1914.zip` | 3,851,390 | 1,226 | `fce0e9fedd156bba8e152674ce784969c778c480ac31994a14bd08659d15369f` |

3. Place them in `incoming/lnb-newspapers/` in the library root
   (`incoming/lnb-newspapers/rzei_1802_1919.zip`,
   `incoming/lnb-newspapers/duze_1887_1909.zip`,
   `incoming/lnb-newspapers/lzpo_1858_1939.zip`,
   `incoming/lnb-newspapers/riru_1895_1939.zip`,
   `incoming/lnb-newspapers/rirt_1901_1914.zip`). All five are required.
4. Run `bin/nabu sync lnb-newspapers` (the grant gate asks once for the
   acknowledgment of the library's terms). Each archive is checked (a
   readable zip whose first member is a segment file of its own title),
   the five are moved into `canonical/lnb-newspapers/` and sha-stamped in
   `.manual-fetch.json`. The parse reads the zips in place — nothing is
   unpacked: 56,999 issues / 1,196,901 segment passages (the 218
   segments with no text after their header mint none).

## What the archives hold

Each member is one segment of one issue:
`<year>/<code><year>[s<series>]n<issue>_<page>_plaintext_s<segment>.txt`
(`1887/duze1887s01n000_001_plaintext_s01.txt`), a 12-line header (title,
subtitle, byline, section, page, issue, year, place, paper, file name,
the library's object link) and the segment's text. A segment is one
article or section block as the library's layout analysis cut it. The
file names carry the year and the issue number, never the day. The text
is the library's uncorrected machine reading (OCR), mostly of Fraktur
type.

## Refresh

A re-sent archive drops the same way; the sha pin makes an identical
re-drop a no-op, and the replaced archive moves to the attic.
