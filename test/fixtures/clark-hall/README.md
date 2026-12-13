# clark-hall fixture

Trimmed REAL excerpt of the Project Gutenberg edition of J. R. Clark
Hall, *A Concise Anglo-Saxon Dictionary for the Use of Students*, 2nd
ed. (1916) — ebook 31543 (released 2010-03-07, updated 2021-04-11).
Retrieved 2026-12-13 from the project's mirror (Gutenberg's robot policy
sends automated clients to the mirrors, not www.gutenberg.org):

- `31543-h.htm` ← https://gutenberg.pglaf.org/3/1/5/4/31543/31543-h/31543-h.htm
  — 5,548,299 bytes, Last-Modified 2021-04-11, sha256
  34324665835507e19f644d23f3578c2bb4d1d4f5a6a0fb428e103830aab28077
- `31543-0.txt` ← https://gutenberg.pglaf.org/3/1/5/4/31543/31543-0.txt
  — 1,927,613 bytes, sha256
  d87f49dbd93b2c2a72291f2774c0501728f4f45d85a01a595f375b2b6bc02291

## Delivery grains

The ebook directory serves:

- `31543-h/31543-h.htm` (+ `images/`) — the HTML edition: every
  headword in `<b class="entry">`, the transcribers' `word_…` anchors and
  resolved links, transcriber's notes as `<p class="notation">` —
  **ACCEPTED** as the one dictionary document.
- `31543-0.txt` — the plain-text edition of the same book, markup
  flattened into `[[…]]`, `#…#`, `=…=` markers — **REJECTED** by rule
  (never fetched; skipped and counted in discovery_skips if present).
  Specimen pinned here: its first 24 lines.
- `31543-0.zip`, `31543-h.zip` — zips of the two editions; `old/` —
  superseded files. Not data the adapter reads.

Inside the HTML, the dictionary is the region from the letter-A heading
to the Gutenberg END marker; the grain is the paragraph (one entry, a
continuing sense paragraph, or a note). Reconciliation of the full file
is in the adapter's class comment (36,700 entries).

## Cut

`31543-h.htm` is byte-verbatim upstream lines, concatenated in order:

| lines | what |
|---|---|
| 1–162 | the head (CSS) through the START marker |
| 416–1170 | the whole LIST OF SIGNS AND ABBREVIATIONS (the sigla keys) and the ADDITIONS heading that closes it |
| 1575–1826 | the dictionary div, the A heading and the first 59 articles (a … āblǣcnes: sense paragraphs, pointer articles without anchors, a transcriber's note) |
| 11703–11710 | ātordrinca and the addenda article ātorgeblǣd (`<p class="addition">`) |
| 154660–154740 | wyrcan … wyred (±wyrd, +wyrdlian) |
| 156654–156684 | the last articles of Y, the closing div, the printer's colophon and the END marker |

`31543-0.txt`: upstream lines 1–24 (the Gutenberg header).

## Refresh

Re-fetch from the mirror and re-cut the same line ranges (verify the
range boundaries still fall on the same paragraphs).
