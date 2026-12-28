# robots — a real robots file for the fetch layer's robots check

- `or-wikisource-robots.txt` — `https://or.wikisource.org/robots.txt`,
  retrieved 2026-12-28, whole and byte-verbatim (it opens with a UTF-8
  byte-order mark). Every Wikimedia wiki serves this one file. Its
  `User-agent: *` group (from line 144) allows `/w/load.php?`,
  `/api/rest_v1/?doc`, `/w/rest.php/site/v1/sitemap` and
  `/wiki/Special:Redirect/page/`, and disallows `/w/`, `/api/`, `/trap/`
  and the special-page namespaces; the groups above it name single
  crawlers.
- `zenodo-robots.txt` — `https://zenodo.org/robots.txt`, retrieved
  2026-12-28, whole: one `*` group disallowing `/api` but allowing
  `/api/records/*/files`, and `Crawl-delay: 10`.
- `clarin-si-robots.txt` — `https://www.clarin.si/robots.txt`, retrieved
  2026-12-28, whole: `Crawl-delay: 5` straight after the `*` agent line,
  `Disallow: /repository/xmlui/bitstream/`, and a bingbot group with its
  own delay of 15.
- `runesdb-robots.txt` — `https://www.runesdb.de/robots.txt`, retrieved
  2026-12-28, whole: a search-engine group with narrow rules, and
  `Disallow: /` for all agents.

Used by `test/robots_txt_test.rb` and `test/robots_gate_test.rb`. Not
refetched: the file changes upstream; the tests pin this reading.
