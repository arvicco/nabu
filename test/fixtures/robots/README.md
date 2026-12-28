# robots — a real robots file for the fetch layer's robots check

- `or-wikisource-robots.txt` — `https://or.wikisource.org/robots.txt`,
  retrieved 2026-12-28, whole and byte-verbatim (it opens with a UTF-8
  byte-order mark). Every Wikimedia wiki serves this one file. Its
  `User-agent: *` group (from line 144) allows `/w/load.php?`,
  `/api/rest_v1/?doc`, `/w/rest.php/site/v1/sitemap` and
  `/wiki/Special:Redirect/page/`, and disallows `/w/`, `/api/`, `/trap/`
  and the special-page namespaces; the groups above it name single
  crawlers.

Used by `test/robots_txt_test.rb` and `test/robots_gate_test.rb`. Not
refetched: the file changes upstream; the tests pin this reading.
