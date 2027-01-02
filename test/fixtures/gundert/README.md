# gundert fixture

Real print pages of Gundert, A Malayalam and English Dictionary (1872) from the Digital Dictionaries of South Asia
(University of Chicago), https://dsal.uchicago.edu/dictionaries/gundert/,
retrieved 2027-01-01 with a plain GET under the library's User-Agent
(`nabu/1.9.0 (+https://nabu.ac)`). Licence: no licence stated on the dictionary's page (an 1872 print).

The tree has the layout the fetch writes into `canonical/gundert/`: one
file per print page, `pages/<nnnn>.html`, the page query's answer.

| Path | Upstream URL | Trim |
|---|---|---|
| `pages/0001.html` | `https://dsal.uchicago.edu/cgi-bin/app/gundert_query.py?page=1` | 13 entries → 6: the first six entries (a … aṃśakam) |
| `pages/1000.html` | `https://dsal.uchicago.edu/cgi-bin/app/gundert_query.py?page=1000` | verbatim (vairāgyam … veൗss, with the run-on derivatives) |
| `pages/1082.html` | `https://dsal.uchicago.edu/cgi-bin/app/gundert_query.py?page=1082` | 15 entries → 4: the first three entries (hōmam, hyaḥ, hradam) and the last (ṟa) |
| `pages/1083.html` | `https://dsal.uchicago.edu/cgi-bin/app/gundert_query.py?page=1083` | verbatim — the REJECTED grain: the first page past the digital text, "Please click next to see digital content for this page." |

A trimmed page drops whole entry divs (`<div>` … `</div>` of the entry
container) and nothing else: the page template, the pagers and every kept
entry are byte-verbatim.

## Delivery grains upstream serves

- the print pages, `gundert_query.py?page=n` — TAKEN, one file per page,
  every entry of the page in print order;
- a page past the end of the digital text (or a print page without
  entries) — answers one "Please click next …" div: skipped by rule,
  pinned above;
- the search result lists (`gundert_query.py?qs=…`), the page images, the
  front matter and the autocomplete/transliteration services — never
  fetched (the pages carry every entry once; the rest carries no entry).
