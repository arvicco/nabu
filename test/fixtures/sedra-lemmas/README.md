# sedra-lemmas fixtures

A real, row-trimmed slice of the **Sedra V data release 5.0** (Beth
Mardutho: The Syriac Institute, ed. George A. Kiraz and James Bennett) —
the same release the `sedra` dictionary source pins
(`https://sedra.bethmardutho.org/releases/v5.0/sedra-2026-10-24.zip`,
sha256 `b1a0bca072f5766fbd44ac5368c1225f9a370957e7cdf9b025ea7e060dd7e89b`),
cut 2026-12-24 from the held copy under `canonical/sedra/`. It feeds the
SEDRA form resolver (`Nabu::SedraLemmaResolver`) and its worker
(`script/sedra_lemma_worker.rb`) — the silver lemma lane for Classical
Syriac — not the dictionary adapter (that one has `test/fixtures/sedra/`).

## Files

- `words.jsonl.gz` — 33 of the release's 65,000 word-form rows, kept
  verbatim (JSON Lines, re-gzipped): every row whose consonantal form
  (`consonantals`, folded with `Normalize.search_form`) equals a token of
  the two sample texts below.
- `lexemes.jsonl.gz` — the 22 lexeme rows of 35,892 those word rows point
  to, kept verbatim, re-gzipped.
- `.zip-fetch.json` — the fetch record of the held release (byte copy): the
  resolver reads the release number from its URL.

## The sample texts (what the slice was cut for)

1. Peshitta, Amos 4:5 as held (`urn:nabu:peshitta:am:4.5`):
   `ܘܐܣܩܘ ܡܢ ܚܡܝܥܐ ܬܘܕܝܬܐ ܘܢܕܘܪܘ ܢܕܪ̈ܐ ܘܫܠܡܘ ܡܛܠ ܕܗܟܢܐ ܪܚܡܬܘܢ ܒܢ̈ܝ ܐܝܣܪܐܝܠ ܐܡܪ ܡܪܝܐ`
2. A vocalized rubric from the British Library Syriac manuscripts
   (`urn:nabu:bl-syriac-manuscripts:10:a1.rubric`, first two words):
   `ܒܐܲܠܵܗܵܐ ܡܫܲܪܸܝܢܲܢ`

What the slice exercises: a token with no SEDRA form (`ܘܢܕܘܪܘ`); a form
whose four lexeme rows share one folded headword (`ܡܢ` — homographs
collapse to one lemma); a form pointing to two different headwords
(`ܒܢܝ` → `ܒܪܐ` "son", `ܒܢܝ` "to build" — the ambiguous case); plural
marks (seyame, U+0308) and vowel points on the input, stripped before the
match.

## License (the release README, verbatim, read 2026-11-22)

> Copyright © 2011–2026 Beth Mardutho: The Syriac Institute. The data in this
> release is licensed under the Creative Commons Attribution-NonCommercial
> 4.0 International licence (CC BY-NC 4.0): you may share and adapt it for
> non-commercial purposes, giving credit to Sedra and Beth Mardutho.
> https://creativecommons.org/licenses/by-nc/4.0/

→ class `nc`. This small attributed slice is redistributed for testing
under those terms. Cite: Sedra, edited by George A. Kiraz and James Bennett.
Beth Mardutho: The Syriac Institute. Data release 5.0 (2026),
https://sedra.bethmardutho.org/releases/v5.0/.
