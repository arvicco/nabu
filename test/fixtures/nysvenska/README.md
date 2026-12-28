# nysvenska fixtures

Retrieved 2026-12-08 from Språkbanken Text's download shelf,
`https://sprakbanken.se/nedladdningar/<id>.xml.bz2` — the URL each corpus's
metadata record names (github.com/spraakbanken/metadata,
`yaml/corpus/<id>.yaml`, `downloads`; every record: `license: CC-BY-4.0`).

## Delivery grains upstream serves

Each corpus record lists three downloads/interfaces:

- the corpus file `<id>.xml.bz2` — Korp XML: `<corpus>` → `<text>` →
  `<paragraph>` (Bellman: also `<page n>`) → `<sentence id>` → `<w>` tokens
  with automatic annotation attributes — **TAKEN**: document = one `<text>`,
  passage = one sentence;
- a token-frequency list `stats_<ID>.txt.zip` (svn.spraakbanken.gu.se) —
  derived counts, no text: not taken;
- the Korp search interface — a query surface, not a download: not taken.

No `<text>` is rejected: 59 texts upstream, 59 documents.

## Files (lines verbatim upstream, cut by text and sentence, stored uncompressed)

The adapter reads `<part>.xml.bz2`; a plain `<part>.xml` (these trims) is read
as is. Each trim keeps the `<corpus>` line, the chosen texts' start tags, the
open paragraph/page tags around the kept sentences, and the closing tags.

- `fsv-nysvenskkronikor/` — Per Brahes krönika (sentences 1–2), Olaus Petris
  Krönika, stil A (sentences 1–2): upstream dates 1585 / 1530.
- `fsv-nysvensklagar/` — Giftermåls balk (1734), sentences 1–2: the same law
  chapter as in `lag1734/` (two digitizations; the part rides the urn).
- `vasabrev/` — Konung Gustaf den förstes registratur del 1 (text 1),
  sentences 200, 201, 202, 208, 209, 215 and 216 (added 2026-12-28), each
  in its own paragraph tags: the editors' regest of a letter, their source
  note ("Efter det i k. Kammar-Archivet …"), the letter's first line, the
  seal note ("Sigillet pä baksidan …"), a dating heading ("Söderköping den
  29 December ."), a running head ("1521 .") and a page number ("9") — the
  editorial marks.
- `vasabibel-nt/` — the one text, sentences 1100 (Lindqvist's 1941
  introduction, added 2026-12-28), 1109 ("Förspråk på thet Nyia
  Testamentet ."), the first sentence after that introduction, and 1181
  (the page marker ") 2 (", added 2026-12-28), each with its paragraph
  tags; upstream year 1526, published 1941.
- `tankebok/` — Stockholms stads tänkebok - Koncept, sentences 9–10: the
  second in a paragraph with a `marginal` heading.
- `bellman/` — Bacchi Tempel (text 2), sentences 1–3: page 1 paragraph, a
  sentence directly under page 3 (outside any paragraph), a page-3 paragraph;
  no date attributes, author "Bellman, Carl Michael (1740–1795)".
- `lag1734/` — 1734 års lag Domareregler (sentence 5; `datefrom="1734"`, a
  bare year) and Giftermåls balk (1734) (sentence 2; no date attributes).

## Whole-corpus dry parse through the adapter (2026-12-08)

| part | texts = documents | sentences = passages | dating |
|---|---|---|---|
| fsv-nysvenskbibel | 2 | 2,472 | 1541 |
| fsv-nysvenskdalin | 1 | 10,747 | 1732–1734 |
| fsv-nysvenskkronikor | 5 | 3,540 | 1530–1585 |
| fsv-nysvensklagar | 2 | 1,249 | 1734 |
| fsv-nysvenskovrigt | 11 | 15,228 | 1519–1778 |
| vasabrev | 2 | 14,557 | 1521–1525 |
| vasabibel-nt | 1 | 43,232 | 1526–1541 (override) |
| tankebok | 3 | 6,243 | 1626 |
| bellman | 19 | 33,479 | 1740–1795 (author's life) |
| lag1734 | 5 | 6,237 | 1734 (2 by corpus fallback) |
| forarbeten1734 | 8 | 85,065 | 1686–1736 (2 by corpus fallback) |
| **total** | **59** | **222,049** | 0 undated, 0 errors, 0 skipped |

Sentence counts equal upstream's: no sentence is empty. Token totals match
the metadata records (e.g. bellman 452,030; vasabrev 253,642, 14,557
sentences on its record).
