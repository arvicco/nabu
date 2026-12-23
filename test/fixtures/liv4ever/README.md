# liv4ever fixtures

Trimmed real files from the Hugging Face dataset `tartuNLP/liv4ever`
(https://huggingface.co/datasets/tartuNLP/liv4ever), revision
2973fa03b73b7e70730dc8905c93c5ea540ed529, retrieved 2026-12-23 from the
`resolve/<revision>/` URLs. The tree mirrors `canonical/liv4ever/`.

| Fixture file | Upstream file | Kept |
|---|---|---|
| train/train.json | train.json (8.5 MB) | all 10 blocks, the first 3 sentence pairs of each, plus pair 954 of the stalte block (no Livonian — the rejected-pair specimen); the first two jeful pairs and the first jeful-2 pair carry no Livonian either |
| dev/dev.json | dev.json | all 6 blocks, the first 2 pairs of each |
| test/test.json | test.json | all 6 blocks, the first 2 pairs of each |
| card/README.md | README.md | whole (the dataset card: licence, sources, citation) |
| liv4ever.py | liv4ever.py | whole — rejected grain specimen (the loader script) |

Trimming re-serializes the JSON with the same keys and values
(`ensure_ascii` off, indent 4); nothing inside a pair is edited.

## Delivery grains

The dataset serves: train/dev/test JSON (ACCEPTED — a list of blocks
`{source, sentences}`; a block is the document, a sentence pair the
passage), README.md (the card — fetched for the record, not parsed),
liv4ever.py and dataset_infos.json (Hugging Face loader machinery — not
fetched, not parsed), `dummy/` (a placeholder zip — not fetched). A pair
whose `liv` is empty mints no passage and is counted in
`discovery_skips` (24 upstream).

## Licence

Card frontmatter: `license: - cc-by-nc-sa-4.0`; the loader script:
`_LICENSE = "CC BY-NC-SA 4.0"`. Citation: Rikters, Tomingas, Tuisk,
Ernštreits, Fishel, "Machine Translation for Livonian: Catering to 20
Speakers", ACL 2022.

## Upstream count

22 blocks (train 10, dev 6, test 6), 57,740 pairs (train 56,488 · dev
503 · test 749): 57,716 with Livonian, 24 without. The card's
per-source sentence counts describe the 2021 collection and are smaller
than the files' (train dictionary block 51,907 pairs against the card's
10,388).
