# steingass fixture

Real print pages of Steingass, A Comprehensive Persian-English Dictionary (1892) from the Digital Dictionaries of South Asia
(University of Chicago), https://dsal.uchicago.edu/dictionaries/steingass/,
retrieved 2027-01-01 with a plain GET under the library's User-Agent
(`nabu/1.9.0 (+https://nabu.ac)`). Licence: CC BY-NC-ND 2.0 (the dictionary's page: "This work is licensed under a Creative Commons License.").

The tree has the layout the fetch writes into `canonical/steingass/`: one
file per print page, `pages/<nnnn>.html`, the page query's answer.

| Path | Upstream URL | Trim |
|---|---|---|
| `pages/0001.html` | `https://dsal.uchicago.edu/cgi-bin/app/steingass_query.py?page=1` | verbatim (the two alif articles) |
| `pages/1500.html` | `https://dsal.uchicago.edu/cgi-bin/app/steingass_query.py?page=1500` | 55 entries → 6: the first six entries (hastī … husrat) |
| `pages/1539.html` | `https://dsal.uchicago.edu/cgi-bin/app/steingass_query.py?page=1539` | 16 entries → 4: the first two entries (yahfūf, yahūd) and the last two (yailā, yayan) |
| `pages/1540.html` | `https://dsal.uchicago.edu/cgi-bin/app/steingass_query.py?page=1540` | verbatim — the REJECTED grain: the first page past the digital text, "Please click next to see digital content for this page." |

A trimmed page drops whole entry divs (`<div>` … `</div>` of the entry
container) and nothing else: the page template, the pagers and every kept
entry are byte-verbatim.

## Delivery grains upstream serves

- the print pages, `steingass_query.py?page=n` — TAKEN, one file per page,
  every entry of the page in print order;
- a page past the end of the digital text (or a print page without
  entries) — answers one "Please click next …" div: skipped by rule,
  pinned above;
- the search result lists (`steingass_query.py?qs=…`), the page images, the
  front matter and the autocomplete/transliteration services — never
  fetched (the pages carry every entry once; the rest carries no entry).
