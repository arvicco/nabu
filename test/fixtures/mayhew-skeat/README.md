# mayhew-skeat fixture

Trimmed REAL excerpt of the Project Gutenberg edition of A. L. Mayhew
and Walter W. Skeat, *A Concise Dictionary of Middle English from A.D.
1150 to 1580* (Oxford, 1888) — ebook 10625 (released 2004-01-01,
updated 2024-10-28). Retrieved 2026-12-13 from the project's mirror
(Gutenberg's robot policy sends automated clients to the mirrors, not
www.gutenberg.org):

- `10625-h.htm` ← https://gutenberg.pglaf.org/1/0/6/2/10625/10625-h/10625-h.htm
  — 2,603,357 bytes, Last-Modified 2024-10-28, sha256
  b21f8a6537dcb6956516d3b13dabc8c6a688fb517208ce24cb9e970dc8229c86
- `10625-0.txt` ← https://gutenberg.pglaf.org/1/0/6/2/10625/10625-0.txt
  — 1,137,887 bytes, sha256
  450e3c18c662ea16a9dcab71a796f2b86ac22597973bc3847ff0f2ed9514edd4

## Delivery grains

The ebook directory serves:

- `10625-h/10625-h.htm` (+ `images/`) — the HTML edition: every headword
  in `<b class = "entry">`, the transcribers' `word_…` anchors and
  resolved links, the authors' notes as `<p class = "notation">`, the
  transcriber's as `<p class = "mynote">` — **ACCEPTED** as the one
  dictionary document.
- `10625-0.txt` — the plain-text edition of the same book (every note a
  bare paragraph) — **REJECTED** by rule (never fetched; skipped and
  counted in discovery_skips if present). Specimen pinned here: its
  first 4 lines.
- `old/` — superseded files. Not data the adapter reads.

Inside the HTML, the dictionary is the region from the letter-A heading
to the ADDITIONS AND CORRECTIONS chapter; the grain is the paragraph.
Reconciliation of the full file is in the adapter's class comment
(11,249 entries).

## Cut

`10625-h.htm` is byte-verbatim upstream lines, concatenated in order:

| lines | what |
|---|---|
| 1–88 | the head (CSS) through the START marker |
| 603–1015 | the Clarendon Press glossaries and the FULL LIST OF AUTHORITIES (the sigla keys), up to the languages heading that closes them |
| 1121–1255 | the A heading and the first 22 articles (the eleven A- prefixes, two addenda articles, Abasshen, Abaue …) |
| 6188–6209 | Bede-man, Beden with the authors' note under it, Bede-sang |
| 15789–15817 | Disciplesse … Disclose, with a transcriber's note |
| 51358–51369 | Sweuen, Sweuenen, Sweuening |
| 62380–62393 | Ȝyng, the transcriber's closing note, the ADDITIONS chapter heading |
| 62857–62860 | the END marker |

`10625-0.txt`: upstream lines 1–4.

## Refresh

Re-fetch from the mirror and re-cut the same line ranges (verify the
range boundaries still fall on the same paragraphs).
