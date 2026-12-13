# ducange fixtures

Trimmed real upstream files of Du Cange, *Glossarium mediae et infimae
latinitatis* (éd. augm., Niort: L. Favre, 1883–1887, 10 vols) in the
École nationale des chartes TEI (the edition of ducange.enc.sorbonne.fr),
as mirrored in the `ducange/` directory of
https://github.com/cceh/kosh_data (branch master, last push 2023-05-09).

Retrieved 2026-12-13 from
`https://raw.githubusercontent.com/cceh/kosh_data/master/ducange/<file>`.
The tree mirrors the clone's layout (`ducange/<file>` under the source
root) so discovery runs on it unchanged.

## What upstream serves in `ducange/` (every grain)

| upstream file | grain | taken? |
|---|---|---|
| `A.xml` … `Z.xml` (24 files: no J, no U) | one letter of the Latin glossarium, one `<entry>` per article | TAKEN — one dictionary document per letter, shelf `ducange` (lat) |
| `glossaire.tei` | the *Glossaire français* (Carpentier's glossary of the French words, with Henschel's additions; vol. 9–10 of the Favre edition) — Old French headwords, one `<entry>` per article | TAKEN — its own dictionary document, shelf `ducange-fr` (fro) |
| `.kosh` | the Kosh search-engine dataset config (lists 23 of the 24 letter files — W.xml is missing from its list) | rejected by rule (apparatus) |
| `ducange_mapping.json`, `ducange_fr_mapping.json` | Kosh Elasticsearch field mappings | rejected by rule (apparatus) |

Within a file the article (`<entry xml:id>`) is the document grain's
unit; `<dictScrap>` paragraphs (with their own ids, `<ENTRY>-<n>`) are
sub-articles and supplements and stay inside their entry. The repo's
other top-level directories (de_alcedo, hiztegibatua, hoenig, tunico,
wordnet_en — other dictionaries) are outside the sparse fetch cone and
not grains of this source.

## The cut

Each trimmed file keeps the upstream lines verbatim: the whole
`teiHeader` (licence included) and `<body>` opener, then the chosen
`<entry>` blocks whole, then the closing tags. No text was edited.

- `ducange/A.xml` — AAGIATUS (Benedictine article with Carpentier and
  Henschel supplements), AAISIENTIA (a Carpentier supplement article),
  AASAMENTUM (points at AAISIENTIA), AASANTIA (a small-caps sub-lemma),
  ABACISTA (a `cRef` pointer at the ABACUS homographs), ABACUS1, ABACUS2
  (homographs), ABATIS (a `<gloss>`), AECENTIA2 (a Henschel article,
  Æ ligature lemma with homograph number).
- `ducange/F.xml` — FEODIUM (the "Feodum … Vide Feudum" pointer; FEUDUM
  itself is 243 KB and not cut), FEUDAGIUM, FEUM.
- `ducange/glossaire.tei` — A, A_AIS (Henschel), AACHIER (bare, `#` and
  `cRef` pointers), AAGIE, AAISIER, CHAMBERLAIN, CHEVEL1 (homograph
  number in the form).
- `ducange/.kosh`, `ducange/ducange_mapping.json`,
  `ducange/ducange_fr_mapping.json` — the rejected grains, whole.

## Licence

The letter files' `teiHeader/availability`: Creative Commons
"Paternité - Pas d'Utilisation Commerciale - Pas de Modification ; 2.0
France" (CC BY-NC-ND 2.0 FR), © École nationale des chartes. The excerpts
are carried unmodified, with attribution, for non-commercial research use.
