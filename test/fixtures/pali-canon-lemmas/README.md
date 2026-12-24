# pali-canon-lemmas fixtures — the lemmatized Pāli canon

Real files from github.com/dangerzig/pali-canon, retrieved **2026-12-24**
from raw URLs pinned to commit `c85ba36fa51a3b3c584978f4b47fedbc77b0426c`
(main, 2026-12-14), e.g.

    https://raw.githubusercontent.com/dangerzig/pali-canon/c85ba36fa51a3b3c584978f4b47fedbc77b0426c/data/lemmatized/kn/dhp.json

Licence: LICENSE-DATA.md (here verbatim, whole): the lemma and
part-of-speech annotations and `evaluation/heldout-dpd/` are CC BY-NC-SA 4.0,
derived from the Digital Pāli Dictionary.

## Delivery grains upstream serves (in the fetched cone)

| Grain | Path | Taken? |
|---|---|---|
| book file, whole-text container `{id, segments}` | `data/lemmatized/abhidhamma/dhatukatha.json` (also dn20, every vinaya and abhidhamma book) | yes — segments, joined by their own ids |
| book file, list container `{…, suttas: [{id, segments}]}` | `data/lemmatized/sn/sn1.json`, `sn/sn35.json` | yes |
| book file, list container `{…, items: [{id, segments}]}` | `data/lemmatized/kn/kp.json`, `kn/dhp.json` (a range text, dhp21-32) | yes |
| segment with no held passage (SuttaCentral's blank layout segment) | `sn35.24:1.5` in `sn/sn35.json` | counted as unheld, never joined |
| run provenance | `data/lemmatized/_stats.json` (whole, verbatim) | read as provenance, never rows |
| gold judgment, located, no `reason` | `evaluation/heldout-dpd/gold_items.jsonl.gz` | yes — rides its token as `gold` |
| gold judgment carrying `reason` (upstream could not place it) | the first two such lines | skipped by rule, counted |

Outside the cone and never fetched: `data/critical/`, `data/collation/`,
the other parsed editions, `data/lemmatizer/`, the rest of `evaluation/`.

## How the files were trimmed

Book files: only the named texts kept (kp1 of kp; dhp21-32 of dhp; sn1.45
of sn1; sn35.24 of sn35), each text whole, the container keys and order
untouched; dhātukathā keeps its first five segments. Re-serialized with
two-space JSON (upstream's own layout). These four texts are the ones whose
held root files are already fixtures under `test/fixtures/suttacentral/`,
so the join is tested against real held text.

The gold file is a line subset of upstream's, re-gzipped: every located,
reason-less line on a kept segment (62), the first two lines carrying a
`reason`, and the first located line whose segment is outside the kept
texts (dhp408:1 — unheld here). 65 lines.

Recipe (any further sample): fetch the book file at the pinned commit,
keep whole texts, and pick the gold lines by `seg_id`.
