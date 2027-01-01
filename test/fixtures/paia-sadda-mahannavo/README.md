# paia-sadda-mahannavo fixture

Real print pages of Sheth, Pāia-sadda-mahaṇṇavo (1923–1928) from the Digital Dictionaries of South Asia
(University of Chicago), https://dsal.uchicago.edu/dictionaries/sheth/,
retrieved 2027-01-01 with a plain GET under the library's User-Agent
(`nabu/1.9.0 (+https://nabu.ac)`). Licence: no licence stated on the dictionary's page (a pre-1930 print).

The tree has the layout the fetch writes into `canonical/paia-sadda-mahannavo/`: one
file per print page, `pages/<nnnn>.html`, the page query's answer.

| Path | Upstream URL | Trim |
|---|---|---|
| `pages/0001.html` | `https://dsal.uchicago.edu/cgi-bin/app/sheth_query.py?page=1` | 22 entries → 5: the first five entries (the a articles) |
| `pages/0900.html` | `https://dsal.uchicago.edu/cgi-bin/app/sheth_query.py?page=900` | 41 entries → 7: the first seven entries (siṃha … sikka) |
| `pages/0952.html` | `https://dsal.uchicago.edu/cgi-bin/app/sheth_query.py?page=952` | 7 entries → 3: the first two entries (hōrā, hōla) and the last (hrāsa) |
| `pages/0953.html` | `https://dsal.uchicago.edu/cgi-bin/app/sheth_query.py?page=953` | verbatim — the REJECTED grain: the first page past the digital text, "Please click next to see digital content for this page." |

A trimmed page drops whole entry divs (`<div>` … `</div>` of the entry
container) and nothing else: the page template, the pagers and every kept
entry are byte-verbatim.

## Delivery grains upstream serves

- the print pages, `sheth_query.py?page=n` — TAKEN, one file per page,
  every entry of the page in print order;
- a page past the end of the digital text (or a print page without
  entries) — answers one "Please click next …" div: skipped by rule,
  pinned above;
- the search result lists (`sheth_query.py?qs=…`), the page images, the
  front matter and the autocomplete/transliteration services — never
  fetched (the pages carry every entry once; the rest carries no entry).
