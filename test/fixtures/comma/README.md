# comma fixtures — CoMMA (comma-project/comma-jsonl)

Retrieved 2026-12-11 from Hugging Face at the pinned revision
`dfaacb6e79900e09f14a9fcd1fb13a1d595c2e0a`:

- `https://huggingface.co/api/datasets/comma-project/comma-jsonl` → `fetch/api-dataset.json`
- `https://huggingface.co/api/datasets/comma-project/comma-jsonl/tree/<rev>` → `fetch/tree.json`
  (three entries kept; `parts_0000.jsonl`'s size and LFS sha256 SWAPPED for the
  trimmed part's — the fetch verifies a part against that pin)
- `https://huggingface.co/datasets/comma-project/comma-jsonl/resolve/<rev>/README.md`
  → `fetch/README.md` (the dataset card; `dataset-card.md` is the fetch's copy)
- four ranged GETs of `parts_0000.jsonl` (bytes 925272965+13161, 929741650+11404,
  929753054+6873, 930042414+2756) → `fetch/parts_0000.jsonl`, the four lines
  concatenated in upstream order: a trimmed part (34,194 bytes). The lines are
  UNTRIMMED — the smallest of the 927-line census, whole.

`fetch/selection.yml` + `fetch/sample.tsv` are the fixture selection (scope
sample; offsets into the trimmed part). The rest of the tree is what the
adapter's own fetch materializes from them in the sample scope (the
fetch test rebuilds it byte for byte): `dataset-card.md`, `selection.json`
(the vendored selection discovery reads) and `sample/<Q-id>.jsonl`, one
verbatim upstream line each.

| Q-id | shelfmark | date | language | passages |
|---|---|---|---|---|
| Q206689 | Chantilly, Bibliothèque et Archives du Château, Ms. 3 | 1301–1400 | fre → fro | 17 + 1 margin |
| Q239912 | Douai, Bibliothèque municipale, Ms. 766 | 1401–1425 | fre → frm | 19 + 1 margin |
| Q209840 | Angers, Bibliothèque municipale, Ms. 166 | 801–1100 | lat | 7 + 1 margin |
| Q240708 | Cambrai, Médiathèque d'agglomération, Ms. 365 | 801–900 | lat | 3 + 1 margin |

## Delivery grains

- the PART — seven JSONL files `parts_0000…0006.jsonl` (26,820,995,350 bytes);
  the all scope takes them whole (sha256-pinned), the sample scope never.
- the LINE — one digitization of one manuscript: metadata first (biblissima_id,
  iiif_manifest, notBefore, notAfter, shelfmark, tokens, language_source,
  language_normalized, language_recategorized, language_categorized), then
  text, margins, lines, pages. **Accepted**: the manuscript (biblissima_id) is
  the document; a manuscript's further digitizations join it (none seen in the
  census — the all-scope test duplicates the Cambrai line to pin the rule).
- REJECTED, by rule: a line with no recognized token (all scope; counted in
  `discovery_skips`). The census's only near-case is Q425606 (parts_0001.jsonl
  @2324760289, 545 bytes, tokens 2 — kept, it has text); no zero-token line
  was seen in 927, so no specimen is pinned.
- the card (README.md) — kept as `dataset-card.md`; `.gitattributes` — not read.
- not this dataset: the project's sibling publications `comma-project/deep-jsonl`
  (the same manuscripts per page and line with coordinates and line scores,
  29+ parts of ~2 GB, NaN tokens make it invalid JSON) and
  `comma-project/alto-dataset` (ALTO XML batches) — other grains of the same
  HTR, not read.

## Upstream quirks the fixtures document

- No page or column breaks in `text`: the passage grain is a block of 20 lines.
- HTR noise as shipped: Q209840 opens `IIIINMMNII MIMIIIIILSMIMIIINMM …`;
  abbreviation marks and MUFI private-use characters (U+F1AC) throughout.
- `language_categorized` (fastText over the text) can disagree with the
  catalogue (`lat` + "Massively French" occurs in the census) — the adapter's
  language rule trusts the catalogue first.
