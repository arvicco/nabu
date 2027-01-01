# molesworth fixture

Real print pages of Molesworth, A Dictionary, Marathi and English (1857) from the Digital Dictionaries of South Asia
(University of Chicago), https://dsal.uchicago.edu/dictionaries/molesworth/,
retrieved 2027-01-01 with a plain GET under the library's User-Agent
(`nabu/1.9.0 (+https://nabu.ac)`). Licence: CC BY-NC-ND 2.0 (the dictionary's page: "This work is licensed under a Creative Commons License.").

The tree has the layout the fetch writes into `canonical/molesworth/`: one
file per print page, `pages/<nnnn>.html`, the page query's answer.

| Path | Upstream URL | Trim |
|---|---|---|
| `pages/0001.html` | `https://dsal.uchicago.edu/cgi-bin/app/molesworth_query.py?page=1` | 33 entries → 9: the first nine entries (a … aūta) |
| `pages/0919.html` | `https://dsal.uchicago.edu/cgi-bin/app/molesworth_query.py?page=919` | 71 entries → 6: the first five entries (padadōṣa … pāta) and the last (lēbhaḷa) |
| `pages/0920.html` | `https://dsal.uchicago.edu/cgi-bin/app/molesworth_query.py?page=920` | 54 entries → 4: the first three entries (vāḍhaāviñja, vāḍhāviñja, vātōnmāna) and the last (sudāmadēva) |
| `pages/0921.html` | `https://dsal.uchicago.edu/cgi-bin/app/molesworth_query.py?page=921` | verbatim — the REJECTED grain: the first page past the digital text, "Please click next to see digital content for this page." |

A trimmed page drops whole entry divs (`<div>` … `</div>` of the entry
container) and nothing else: the page template, the pagers and every kept
entry are byte-verbatim.

## Delivery grains upstream serves

- the print pages, `molesworth_query.py?page=n` — TAKEN, one file per page,
  every entry of the page in print order;
- a page past the end of the digital text (or a print page without
  entries) — answers one "Please click next …" div: skipped by rule,
  pinned above;
- the search result lists (`molesworth_query.py?qs=…`), the page images, the
  front matter and the autocomplete/transliteration services — never
  fetched (the pages carry every entry once; the rest carries no entry).
