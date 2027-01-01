# platts fixture

Real print pages of Platts, A Dictionary of Urdu, Classical Hindi, and English (1884) from the Digital Dictionaries of South Asia
(University of Chicago), https://dsal.uchicago.edu/dictionaries/platts/,
retrieved 2027-01-01 with a plain GET under the library's User-Agent
(`nabu/1.9.0 (+https://nabu.ac)`). Licence: CC BY-NC-ND 2.0 (the dictionary's page: "This work is licensed under a Creative Commons License.").

The tree has the layout the fetch writes into `canonical/platts/`: one
file per print page, `pages/<nnnn>.html`, the page query's answer.

| Path | Upstream URL | Trim |
|---|---|---|
| `pages/0001.html` | `https://dsal.uchicago.edu/cgi-bin/app/platts_query.py?page=1` | verbatim (the alif and the three ab articles) |
| `pages/0392.html` | `https://dsal.uchicago.edu/cgi-bin/app/platts_query.py?page=392` | 41 entries → 7: the first six entries (the four jang homographs, jangāl, jangāh) and the last (janwāsat) |
| `pages/1254.html` | `https://dsal.uchicago.edu/cgi-bin/app/platts_query.py?page=1254` | 39 entries → 4: the first three entries (yoṅ, yauna, yauvana) and the last (ye-ī, with its two equivalent headwords) |
| `pages/1255.html` | `https://dsal.uchicago.edu/cgi-bin/app/platts_query.py?page=1255` | verbatim — the REJECTED grain: the first page past the digital text, "Please click next to see digital content for this page." |

A trimmed page drops whole entry divs (`<div>` … `</div>` of the entry
container) and nothing else: the page template, the pagers and every kept
entry are byte-verbatim.

## Delivery grains upstream serves

- the print pages, `platts_query.py?page=n` — TAKEN, one file per page,
  every entry of the page in print order;
- a page past the end of the digital text (or a print page without
  entries) — answers one "Please click next …" div: skipped by rule,
  pinned above;
- the search result lists (`platts_query.py?qs=…`), the page images, the
  front matter and the autocomplete/transliteration services — never
  fetched (the pages carry every entry once; the rest carries no entry).
