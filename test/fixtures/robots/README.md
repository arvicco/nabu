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

- `github-robots.txt` — `https://github.com/robots.txt`, retrieved
  2026-12-31, whole: its `User-agent: *` group (from line 618)
  disallows `/*/archive/` (line 646), `/*/raw/` (line 649) and
  `/*/*/download/*` (line 841), among the site's generated pages; the
  group above it names AI crawlers only.
- `clarino-robots.txt` — `https://clarino.uib.no/robots.txt`, retrieved
  2026-12-31, whole: two search engines admitted, `Disallow: /` for all
  other agents (line 8).
- `fdr-hamburg-robots.txt` — `https://www.fdr.uni-hamburg.de/robots.txt`,
  retrieved 2026-12-31, whole: groups naming single crawlers, then a `*`
  group disallowing `/deposit`, `/login`, `/search`, `/api` (line 224)
  and `/admin/`, with `Crawl-delay: 10`.
- `gitlab-rlp-robots.txt` — `https://gitlab.rlp.net/robots.txt`,
  retrieved 2026-12-31, whole: GitLab's stock file, its `*` groups
  disallowing `/*/archive/` (line 65) among the generated pages, then a
  long list of named AI crawlers.
- `sourceforge-downloads-robots.txt` —
  `https://downloads.sourceforge.net/robots.txt`, retrieved 2026-12-31,
  whole: four search engines kept off timestamped links, and
  `Disallow: /` for all agents (line 26).

Used by `test/robots_txt_test.rb`, `test/robots_gate_test.rb` and
`test/robots_rulings_test.rb` (the host declarations of
`config/robots_rulings.yml`, worded from these files). Not
refetched: the file changes upstream; the tests pin this reading.
