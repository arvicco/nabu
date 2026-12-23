# lnb-newspapers fixtures (National Library of Latvia, public-domain newspapers)

Five zips named as the received archives, each a TRIMMED-REAL re-pack of
members of the National Library of Latvia's plain-text archive of one
title (received 2026-12-22, sent on request; no public download):

| archive as received | title | members | sha256 |
|---|---|---|---|
| `rzei_1802_1919.zip` (874 MB) | Rigasche Zeitung | 345,217 | `6b52dd67c3aec465c97daa40361615ccac18d566a4634524cac529af8d26efa6` |
| `duze_1887_1909.zip` (452 MB) | Düna-Zeitung | 117,024 | `aefcbf9b78cfea80885fc1c68293c26bdc190c5958c608e80f709f581e3a3ae6` |
| `lzpo_1858_1939.zip` (590 MB) | Libausche Zeitung | 215,871 | `488d127d68d5c585fe0b790c5aa39bf59f9199e9b705d7b7455ea4f27876daf0` |
| `riru_1895_1939.zip` (1.07 GB, ZIP64) | Rigasche Rundschau | 517,781 | `bc71f904f61a5a596732e8453948a73353141f859d5142e987845877e91af728` |
| `rirt_1901_1914.zip` (3.9 MB) | Illustrierte Beilage der Rigaschen Rundschau | 1,226 | `fce0e9fedd156bba8e152674ce784969c778c480ac31994a14bd08659d15369f` |

Dataset records (the citation the library asks for): Rigasche Zeitung
https://dom.lndb.lv/data/obj/1062448, Düna-Zeitung
https://dom.lndb.lv/data/obj/1722906, Libausche Zeitung
https://dom.lndb.lv/data/obj/1722933, Rigasche Rundschau
https://dom.lndb.lv/data/obj/1723129.html, the illustrated supplement
https://dom.lndb.lv/data/obj/1723137.

Licence: the newspapers (1802–1939) are in the public domain; the library
sent the archives (email, 2026-12-21) asking that it be acknowledged, the
dataset records cited, and the library told of publications. Public
domain text, so the sample sits in the public tree.

## Delivery grains (census of the five archives, 2026-12-23)

| grain | count | taken? |
|---|---|---|
| segment file `<year>/<code><year>[s<series>]n<issue>_<page>_plaintext_s<segment>.txt` | 1,197,119 | YES — one passage each, grouped into one document per issue (56,999 issues) |
| a segment with no text after its header | a few hundred (see the adapter's class note) | no passage — listed in the issue's `empty_segments` |
| directory entries, any other member | 0 | — (any would count as unrecognized at discovery) |
| METS/ALTO page files, PDFs | not delivered | the library gives them only in joint projects or for a fee |

Every member is a 12-line header (`title`, `subTitle`, `creator`,
`section`, `articlePage`, `issue`, `publicationYear`, `publicationPlace`,
`sourceTitle`, `fileName`, `uriDOM`, `publicationLink` — the supplement's
headers lack the last), a blank line, then the segment's OCR text, which
repeats the article's printed heading. A segment is one article or one
section block as the library's layout analysis cut it.

## What is here (members verbatim, nothing edited)

- `rzei_1802_1919.zip` — Rigasche Zeitung 1802 Nr. 1 (the archive's
  first issue, all 11 segments: dispatches from St. Petersburg, Paris,
  the Hague …) and two segments of 1826 Nr. 66 (a dispatch and a
  Russian-language official notice, "Публикацiя" — the Cyrillic case).
- `duze_1887_1909.zip` — one segment of `duze1887s01n000` (the issue the
  library could not number: its header prints 416) and four of 1901
  Nr. 145, two of them header-only (s16, s17 — the empty-segment rule).
- `lzpo_1858_1939.zip` — two segments of 1858 Nr. 5 (the first year, page
  4: announcements, arriving travellers) and two of 1915 Nr. 1, both
  Latvian (the German-occupation Libau issue's Latvian page).
- `riru_1895_1939.zip` — two segments of 1906 `n18` (a two-digit issue
  number, no series part) and three of 1935 Nr. 1 (`s01` series, the
  1930s Antiqua type). Re-packed as ZIP64 (`zip -fz`), as the received
  archive is.
- `rirt_1901_1914.zip` — two segments of the double issue `n007-008`
  of 1906: Siegfried von Vegesack's poems, with byline and subtitle.

Recipe: for each member, `unzip -p <archive> <member>` into
`<code>/<year>/<file>` of an empty directory, then from inside
`<code>/`: `find . -type f | sed 's|^\./||' | sort | TZ=UTC zip -X -D -q
<archive> -@` (add `-fz` for riru). The member lists are those above
(the adapter test names every stem).
