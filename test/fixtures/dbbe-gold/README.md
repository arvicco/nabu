# dbbe-gold fixture

Retrieved 2026-12-24 from github.com/coswaele/ByzantineGreekDatasets at
commit `0b0133a97f8dd39190ffcc5ceeb3a6597ba5958d` (main, 2025-09-17): the
linguistic gold standard of the Database of Byzantine Book Epigrams
(Colin Swaelens, Ilse De Vos and Els Lefever, "Linguistic annotation of
Byzantine book epigrams", Language Resources and Evaluation 59 (2025)
109–134, doi:10.1007/s10579-023-09703-x).

- `lingAnn_GS_medievalGreek.tsv`:
  https://raw.githubusercontent.com/coswaele/ByzantineGreekDatasets/0b0133a97f8dd39190ffcc5ceeb3a6597ba5958d/lingAnn_GS_medievalGreek.tsv
  — whole file 321,697 bytes, 10,044 CRLF lines, sha256
  `7f8d103faf3c44d7cfab10edd5df2453cbc3bba92b03c556470d2332c204441d`.
- `LICENSE`: the repository's licence file, whole ("CC0 1.0 Universal").
- `README.upstream.md`: the repository's README.md, whole (its licence
  section reads "Unless stated otherwise, the datasets are released under
  the CC BY 4.0 License").

## Delivery grains

| Grain | Taken? |
|---|---|
| `lingAnn_GS_medievalGreek.tsv`: one token per line — form, nine-position part-of-speech/morphology tag, lemma; no ids, no boundaries | **taken** — the tokens are laid on the held dbbe occurrence verses (the module mints no documents) |
| `STS_benchmark_medievalGreek.tsv`: 300 verse pairs with similarity judgements | not taken: pair scores, no tokens or lemmas (no specimen: the module reads one named file and nothing else in its tree) |
| `LICENSE`, `README.md` | licence evidence (kept here) |

## The trim

The TSV keeps upstream lines 1–20 (the sample's first epigrams, which the
dbbe fixture archive does not hold — the unmatched case, with a quoted
`","` comma line) and lines 5070–5200 (the run that annotates occurrence
17332 of the dbbe fixture archive, verses 1–17, with the neighbouring
epigrams' lines on both sides), byte for byte, CRLF kept.
