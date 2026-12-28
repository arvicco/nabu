# LexLep Character fixtures (`lexlep-characters`)

Real pages for the `lexlep-characters` sign-list module
(`Nabu::Adapters::LexlepCharacters`; read by
`Nabu::SignLists::WikiCharacters`). Retrieved **2026-12-28** from
`https://lexlep.univie.ac.at/api.php` in the fetcher's own batch shape
(`generator=categorymembers&gcmtitle=Category:Character` with
`prop=revisions&rvprop=content|ids|timestamp&rvslots=main` — the whole
category in one response); the `wikitext` is byte-verbatim inside the
`Nabu::WikiFetch` envelope. See `test/fixtures/lexlep/README.md` for the
licence layers verbatim (class `nc`, confirmed by the maintainer's reply by
email, C. Salomon, 2026-07-20). The wiki serves no robots.txt (404,
2026-12-28).

## Delivery grains (api.php `categoryinfo`, 2026-12-28)

The wiki serves Inscription, Object and Site pages (the `lexlep` source),
Word and Morpheme pages (`lexlep-words`), **Character 34** (this module)
and Reference pages (not taken). A Character page is one sign of the
Lepontic alphabet: a `{{character}}` block (`name`, `sortform`, `phoneme`,
sometimes `script`; `checklevel` and `problem` are the editors' workflow
and are not read) and the editors' prose. All 34 pages carry the block:
34 entries. No page of the category is rejected; the rejected grains are
the other categories.

## Pages

- `A` — alpha, `phoneme={{p|a}}, {{p|ā}}, …` (several sounds listed).
- `Ś` (`%C5%9A`) — san/sade, `phoneme={{p|ts|t<sup>s</sup>}}, {{p|d}} (?)`
  (the display slot and the editors' doubt kept).
- `Ψ` (`%CE%A8`) — chi, `phoneme={{p|χ}}, {{p|g}}` (Old Italic KHE).
- `X` — ksi, `phoneme=/{{p|k}}{{p|s}}/, {{w|10}}` (a written-out cluster
  and a numeral value).
- `1 (character)` — the numeral one; the title's disambiguator is dropped.
- `separator` — the word separator, `phoneme=word border` (prose kept).
