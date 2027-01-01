# A MediaWiki continuation pair (tr.wikisource.org)

Retrieved 2027-01-01 from `https://tr.wikisource.org/w/api.php`, two
serial requests:

1. `batch-1.json` — `action=query&format=json&maxlag=5&prop=revisions|categories
   &rvprop=content|ids|timestamp&rvslots=main&cllimit=1
   &titles=Orhun Yazıtları|Orhun Yazıtları (Kül Tigin)`
2. `batch-2.json` — the same request with the first answer's `continue`
   object passed back whole: `clcontinue=5338|Anlam_ayrımı_sayfaları`,
   `continue=||revisions`.

`cllimit=1` makes the API split one batch's category lists across two
answers, the continuation a batch of large pages meets on the
result-size cap (`rvcontinue`). The pair shows the API's own shapes: the
first answer carries both pages' revisions, one page's category and a
`continue` object; the second repeats both pages without revisions
(the `continue=||revisions` marker says that module is done) and carries
the other page's category.

Trimmed: each page's wikitext is cut to its first 240 characters;
everything else is as served. Site text CC BY-SA 4.0.
