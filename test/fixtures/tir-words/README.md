# TIR Word and Morpheme fixtures (`tir-words`)

Real pages for the `tir-words` dictionary adapter
(`Nabu::Adapters::TirWords`, the TIR values over the
`Nabu::Adapters::LexlepWords` machinery). Retrieved **2026-12-26** from
`https://tir.univie.ac.at/api.php` in the fetcher's own batch shape
(`prop=revisions&rvprop=content|ids|timestamp&rvslots=main`); the
`wikitext` is byte-verbatim inside the `Nabu::WikiFetch` envelope. See
`test/fixtures/tir/README.md` for the wiki family and the licence layers
verbatim (one wiki, one `nc` posture, confirmed by the maintainer's reply
by email, C. Salomon, 2026-07-20).

## Delivery grains (api.php `categoryinfo`, 2026-12-26)

The wiki serves its content as pages in categories: Inscription 389 ·
Object 294 · Site 82 (the `tir` source) · **Word 155** · **Morpheme 11**
(this source) · Character and Reference pages (not taken). A crawled page
is one dictionary entry. Rejected inside the crawled categories: a page
without the category's entity block — the wiki's `unknown` hub page sits
in Category:Word but carries only `{{#ask:…}}` queries ("This page is
needed to link to in the case of incomplete data"); it is skipped by rule
and counted in `discovery_skips`. Reconciliation: Word 155 = 154 entries
+ 1 skipped; Morpheme 11 = 11 entries; 165 entries expected. No title is
shared between the two categories.

## Pages

- `esimnesi` — a full entry: grammar, `lemma=esimn-`, morphemic analysis
  `esimne{{m|-si}}`, and a long Commentary with three attestation tables
  (`{| … |}` rows with `[[index::ST-3]]` property links) — the table and
  property-link flattening.
- `φelna` (`%CF%86elna`) — a Greek-letter headword (feminine name in the
  nominative); its `problem=` param is the editors' internal note, kept
  out of the entry.
- `)le` (`%29le`) — a fragment title with the Leiden bracket, verbatim.
- `-ke` (Morpheme) — `language=Raetic, Etruscan` (the first named
  language is the entry's), no meaning but a `function` (the gloss).
- `unknown` — the rejected-grain specimen (no `{{word}}` block).
