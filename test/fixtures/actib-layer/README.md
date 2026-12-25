# ACTib token layer fixtures

Real trims of the three held trees `Nabu::ActibTokenLayer` reads, plus the
held text of the passages they anchor. Nothing was edited inside a line.

## actib/pos/

ACTib v2.0 — The Annotated Corpus of Classical Tibetan (Meelen, Hill &
Faggionato), Zenodo record 3951503 (DOI 10.5281/zenodo.3951503), file
`SegPOS-eKangyur_July2020.zip`, pos layer. Licence: cc-by-4.0 on the
Zenodo record (re-read through the record API 2026-12-25); the zip
carries no licence file. Copied 2026-12-25 from the held
`canonical/actib/pos/`.

- `UT4CZ5369-I1KG9127-0000.txt` — lines 1–60 of BDRC volume I1KG9127
  (Esukhia volume 1, the Vinaya): pages p1–p3 whole and the head of p4.
  Carries the doubled-slash tokens (`བསྟུ//n.prop`, `ln4//line.num`).
- `UT4CZ5369-I1KG9131-0000.txt` — lines 634–667 of volume I1KG9131: page
  p22 and the head of p23. Its line marker `ln7/numeral` is one of the
  1,494 line markers upstream tags with something other than `line.num`.

Delivery grain: one file per volume, one utterance per line, tokens
`form/tag` with inline `p<N>/page.num` and `ln<N>/line.num` markers and
`<utt>` breaks. The seg layer (bare forms) is not read by this lane.

## nabu-data/xct/actib-anchors/anchors/

Nabu's own published anchor map (nabu-data `xct/actib-anchors`, as held in
`canonical/nabu-data`): the rows of the trimmed passages, header kept, from
shards I1KG9127.csv and I1KG9131.csv. Row `toh1-1:2b.1` is a `near` row
(ACTib's letters differ by one) — the parity-failure specimen.

## classical-tibetan/archive/

The lemma lookup tables of the Classical Tibetan Corpus
(github.com/tibetan-nlp/classical-tibetan-corpus, CC BY 4.0 per its
README), as held in `canonical/classical-tibetan/archive/`:
`nonverbs-with-lemmas.txt` whole (636 lines); `verbs-with-lemmas.txt`
filtered to the rows whose form + tag occur in the pos trims above.

## passages.tsv

`urn<TAB>text` of the 14 anchored passages exactly as the live catalog
holds them (derge-kangyur, Public Domain; toh1-1 1b.1–2b.1 and toh2
11b.6–11b.7), read 2026-12-25.
