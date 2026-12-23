# omagyar fixtures

Retrieved 2026-12-23 from the Old Hungarian Corpus (Ómagyar korpusz,
https://omagyarkorpusz.nytud.hu/en-texts.html). Each text's tsv is served at
`https://omagyarkorpusz.nytud.hu/documents/<lib>/<sigle>/rmkinput`; the
tree here mirrors `<lib>/<sigle>/rmkinput` as the adapter's fetch lays it
out in canonical/.

## Delivery grains upstream serves (per text, paths built by js/texts.js)

| grain | taken? |
|---|---|
| `rmkinput` — "a tsv file containing every text processing level and metadata": locus columns, original word, normalized word, interpretation, prefix, remark, lemma, morphology; blank line = sentence break | **the grain read** (minor text = document; each letter = document; each Bible book = document) |
| `3a/<s>_3a.txt` — original orthography, plain | not fetched: the same words as the tsv's original column, without its loci |
| `norm/<s>_4.txt` — normalized, plain | not fetched: the tsv's normalized column |
| `morf/<s>_univ.txt` — CoNLL-U | served for codices only (404 for all 30 texts taken here) |
| `scan/<s>.pdf` | not fetched: a typeset rendering of the 3a text |
| `<s>_README_en.txt` | not fetched: per-text source and token-count notes |
| the `kodexek/` library (47 codices) | not fetched: held through the `hgds` source |

Because only the tsv grain is fetched, there is no rejected grain to pin
inside canonical/.

## Files here

- `kisebbek/HB/rmkinput` — Funeral Sermon and Prayer, whole (6,656 bytes)
- `kisebbek/Cant/rmkinput` — Cantio Petri Berizlo, whole (stanza + line loci)
- `kisebbek/Level/rmkinput` — the letters collection, TRIMMED to letters 1–3 (upstream 6.8 MB, 244 letters; the file has no sentence breaks)
- `bibliak/Karoli/rmkinput` — Károli 1590, TRIMMED: the header, the first front-matter sentences (book key `Bev_1`), Matthew 1 to verse 4 with its headings, and the opening of Mark 1 (upstream 5.9 MB); cuts at sentence breaks
- `bibliak/Heltai/rmkinput` — Heltai 1565, TRIMMED: the header and the sentences around Luke 9:10–11, which carry a stray locus-only row (book key `,`, no words) the parser drops (upstream 5.8 MB)

Re-cut: download the five tsv files and cut as described (sentence
boundaries; Level at the first row of letter 4).
