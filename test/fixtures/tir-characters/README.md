# TIR Character fixtures (`tir-characters`)

Real pages for the `tir-characters` sign-list module
(`Nabu::Adapters::TirCharacters`; read by `Nabu::SignLists::WikiCharacters`).
Retrieved **2026-12-28** from `https://tir.univie.ac.at/api.php` in the
fetcher's own batch shape (`generator=categorymembers&gcmtitle=Category:Character`
with `prop=revisions&rvprop=content|ids|timestamp&rvslots=main` — the whole
category in one response); the `wikitext` is byte-verbatim inside the
`Nabu::WikiFetch` envelope. See `test/fixtures/tir/README.md` for the wiki
family and the licence layers verbatim (one wiki, one `nc` posture,
confirmed by the maintainer's reply by email, C. Salomon, 2026-07-20). The
wiki serves no robots.txt (404, 2026-12-28).

## Delivery grains (api.php `categoryinfo`, 2026-12-28)

The wiki serves its content as pages in categories: Inscription 389 ·
Object 294 · Site 82 (the `tir` source) · Word 155 · Morpheme 11
(`tir-words`) · **Character 37** (this module) · Reference pages (not
taken). A Character page is one sign of the Raetic alphabets: a
`{{character}}` block (`name`, `sortform`, `phoneme`; the editors'
`checklevel` and `problem` notes are workflow and are not read) and the
editors' prose. Rejected inside the category: a page with no
`{{character}}` block — `$`, "Recurring sign of (yet) unknown meaning",
carrying only a semantic property and a query; it gives no entry.
Reconciliation: 37 pages = 35 entries + `$` + `§` (the section-sign page, also without a block).

## Pages

- `A` — alpha, `sortform=01`, `phoneme={{p|a}}` (Old Italic A).
- `Θ` (`%CE%98`) — theta, `phoneme={{p||t}}` (the phoneme in the second
  slot); St. Andrew's cross in the Raetic alphabets, Old Italic THE.
- `Þ` (`%C3%9E`) — the Raetic special character, `phoneme={{p|z}}`: no Old
  Italic letter of its own.
- `1` — the numeral one (Old Italic NUMERAL ONE).
- `Lpunct` — the L-punctuation ligature, `phoneme={{p|l}} + syllable structure`.
- `symbol` — `name={{#show:$|?name}}`, a name the wiki computes: not stated.
- `$` (`%24`) — the rejected-grain specimen (no `{{character}}` block).
