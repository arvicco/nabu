# luebben-walther fixture

Trimmed REAL excerpt of the Project Gutenberg edition of August Lübben
and Christoph Walther, *Mittelniederdeutsches Handwörterbuch* (Norden
and Leipzig, 1888) — ebook 61948 (released 2020-04-26, updated
2024-10-17). Retrieved 2026-12-13 from the project's mirror
(Gutenberg's robot policy sends automated clients to the mirrors, not
www.gutenberg.org):

- `61948-h.htm` ← https://gutenberg.pglaf.org/6/1/9/4/61948/61948-h/61948-h.htm
  — 2,942,661 bytes, Last-Modified 2024-10-17, sha256
  2acf96534f9f073367bdfeba40e0c56caf465c1d310cac9e9f513bc5f9e91c3c
- `61948-0.txt` ← https://gutenberg.pglaf.org/6/1/9/4/61948/61948-0.txt
  — 2,195,363 bytes, sha256
  c447162bb80718618befd44905c77625cb25c7c147a2f453719c9f4d5e2d41e7

## Delivery grains

The ebook directory serves:

- `61948-h/61948-h.htm` — the HTML edition: each article a `<p>`
  opening with the bold head, glosses in `<i>`, the book's
  non-italic insertions in `<span class="nm">` — **ACCEPTED** as the
  one dictionary document.
- `61948-0.txt` — the plain-text edition (`=bold=`, `_italic_`,
  `*roman*` markers; "about 31.4k entry lines") — **REJECTED** by rule
  (never fetched; skipped and counted in discovery_skips if present).
  Specimen pinned here: its first 6 lines.
- `old/` — superseded files. Not data the adapter reads.

Inside the HTML, the dictionary is the region from the A heading to the
transcribers' notes; the grain is the paragraph. Reconciliation of the
full file is in the adapter's class comment (31,398 entries).

## Cut

`61948-h.htm` is byte-verbatim upstream lines, concatenated in order:

| lines | what |
|---|---|
| 1–95 | the head (CSS) through the START marker |
| 411–498 | the A heading and the first 26 articles (a … achtbarheit: the acht homographs, acht(-, ach-, ac)bar) |
| 2339 | (ambachts)-, amptsbêr — a bracketed first element |
| 4146–4148 | (bak-), backisern |
| 4177–4179 | b<b>alch-penninge</b> — the head's first letter outside the bold |
| 21307–21308 | grôtmodigen — an unbolded head |
| 23097–23111 | hense, hanse … henser |
| 72583–72591 | the V heading, the authors' letter note, fabele |
| 91268–91289 | wur … wût-scherre (the pointer article wûste = wôste), the Z heading, the transcribers' notes that close the region |

`61948-0.txt`: upstream lines 1–6.

## Refresh

Re-fetch from the mirror and re-cut the same line ranges (verify the
range boundaries still fall on the same paragraphs).
