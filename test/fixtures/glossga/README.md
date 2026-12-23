# glossga fixture

REAL samples of the Glossarium Græco-Arabicum (glossga.bbaw.de; the
Bochum lexical project of Gerhard Endreß, Rüdiger Arnzen and Yury
Arzhanov, served by the Berlin-Brandenburg Academy of Sciences and
Humanities' TELOTA team) through its keyless JSON API at
https://glossga.bbaw.de/api. Retrieved 2026-12-21 with three paced GETs
(plus the API index and robots.txt):

- `api/words-page-1-limit-20.json` — `/api/words?limit=20&page=1`, the
  first 20 word records (all from Aelianus, *Tactica theoria*, source
  100001), re-serialized (JSON.generate of the parsed body: the server
  escapes non-ASCII as `\uXXXX`, the copy writes UTF-8). Its `meta` block
  is upstream's: total 108,459, last_page 5,423 at limit 20.
- `records/100001.jsonl` — the same 20 records, one per line in id order,
  exactly as the fetch lands them (`records/<source id>.jsonl`); the
  fetch test asserts the file is byte-for-byte what it lands from the
  page above, so nothing else is added to it.
- `held/records/100001.jsonl` — the held read's Aelian work file's 21st
  line (record 100023), copied byte-for-byte on 2026-12-23: an EMPTY
  file card — no word on either side, only the card image — the specimen
  of the first record class skipped by rule. It lives apart from
  `records/` (which the adapter discovers) so the fetched file above stays
  exactly the fetch's output; the adapter test appends it to a copy of
  `records/100001.jsonl`, rebuilding the held read's first 21 lines.
- `records/100002.jsonl` — two lines of the held read's Alexander work
  file (copied byte-for-byte 2026-12-23): its first record (101051, an
  entry) and record 101152, an Arabic word (دعا, root dʿw) whose Greek
  side was never keyed — the specimen of the second record class skipped
  by rule. On the held read the two classes count 7,828 and 18,598 of
  upstream's 108,459 records; 82,033 are entries.
- `sources.json` — `/api/sources?limit=500`, whole (80 works, one page),
  re-serialized the same way; the works' own `words_count` sum to 108,456.
- `authors.json` — `/api/authors?limit=500`, whole (38 persons: 25 with
  background greek, 13 arabic), re-serialized.
- `api/index.json` — `/api`, the API's own self-description (endpoints,
  paging rules, the licence object), re-serialized.
- `api/robots.txt` — `/robots.txt`, byte-verbatim.

## Delivery grains (from the API index)

| Grain | Endpoint | Taken? |
|---|---|---|
| word record | `/api/words` (paged, max 500) | **taken** — the entry |
| work | `/api/sources` | taken as the `sources.json` sidecar |
| person | `/api/authors` | taken as the `authors.json` sidecar |
| filecard | `/api/filecards` (81,577 card images) | rejected — images; each word record already names its card's image URL |
| one word | `/api/words/{id}` | rejected — the same record |
| alternative listings | `/words/greek[/letter]`, `/words/arabic[/letter]`, `/words/arabic/roots…`, `/words/pos/…`, `/words/sources/{id}` | rejected — views of the same records |

The rejected grains are never requested, so none can reach the canonical
tree and none is pinned here; the API index documents them.

## Licence (read 2026-12-21)

Every API body: `"license":{"name":"CC BY 4.0","url":"https://creativecommons.org/licenses/by/4.0/","attribution":"Glossarium Græco-Arabicum, Berlin-Brandenburg Academy of Sciences and Humanities","website":"https://glossga.bbaw.de"}`.
Site footer: "GlossGA of the Berlin-Brandenburg Academy of Sciences and
Humanities - Telota DH is licensed under CC BY 4.0". robots.txt:
`User-agent: *` / `Disallow:` (nothing disallowed). CC BY 4.0 permits
redistribution with attribution, so the fixture is public.
