# barhebraeus fixtures

Real files of the Open Seforim OCR of Barhebraeus's Chronography (Bedjan
1890), https://github.com/openseforim/barhebraeus, tag v2026.11.23 (the
Zenodo release, doi:10.5281/zenodo.24458149), whose data/text tree
(d96527ec) equals the main branch's on 2026-12-26. Retrieved 2026-12-26,
byte-verbatim, whole. Licence: "The OCR text, the transliteration, the
corrections and the build scripts: CC BY-SA 4.0 (see LICENSE), © 2026
Ezra Brand. Bedjan's edition (Paris 1890) is in the public domain."
(README, verbatim).

## Delivery grains

- `data/text/pNNN.txt` — one printed page of the OCR in logical order,
  one printed line per line (599 files; the reader's own count "Complete
  · 599 pages"). TAKEN: one document per page.
- `data/kraken/pNNN.raw.txt` — the same OCR in visual order (a
  duplicate). REJECTED; pinned: `data/kraken/p010.raw.txt`.
- `data/translation/` (a machine English translation by a language
  model), `data/ft/` and `data/translate_test/` (fine-tuning and model-test
  material), `data/qa/` (the check tables), `docs/` (the rendered
  reader) — REJECTED, not pinned (the fetch's sparse cone excludes every
  rejected grain; the adapter counts any it finds in a tree by rule).

## Pinned pages

- `data/text/p001.txt` — the preface (no page number line).
- `data/text/p128.txt` — the project's pilot check page (the locusts of AD
  784, "1095" read as 1025); opens with the page number 128 and the
  running head.
- `data/text/p599.txt` — the last page; opens with "509", the page number
  misread.

Refresh: copy the same files from the tag.
