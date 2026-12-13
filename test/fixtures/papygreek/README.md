# PapyGreek Treebanks fixtures

Real upstream files from the PapyGreek Treebanks release (CLAUDE.md
fixture rules: real files only, here whole and byte-verbatim).

- **Retrieved:** 2026-12-13, from
  <https://github.com/papygreek/papygreek-treebanks>, tag `v3.0`
  ("Version 3.0 (10 October 2023)").
- **License:** README: "The treebanks are licensed under a CC BY-SA 4.0
  License (see LICENSE file)"; LICENSE is the CC BY-SA 4.0 legal code
  ("Attribution-ShareAlike 4.0 International"). Credit the PapyGreek
  project (Digital Grammar of Greek Documentary Papyri, University of
  Helsinki) and the annotators each file names.
- **Layout:** mirrors upstream: `documentary/<series>/<file>.xml`
  (upstream's own README is not copied: this file stands in its place).

## Delivery grains (upstream serves)

| Grain | Upstream count (v3.0) | Adapter |
|---|---|---|
| `documentary/<series>/<file>.xml` — one papyrus or ostracon per file, both annotated layers | 558 files in 44 series directories; README: 558 texts, 4,557 sentences, 65,702 tokens | **the document** (sentence = passage) |
| `README.md`, `LICENSE` | 2 files | read by no code (the README carries the counts and the licence statement) |

There is no other grain: every file of the release is one treebanked
text, so nothing is skipped by rule.

## Files

| Fixture | Sentences | Role |
|---|---|---|
| `documentary/upz/upz.1.29.xml` | 3 | three hands, two TM/HGV texts on one papyrus (`tm_id="3420 3420"`, `hgv_id="3420a 3420b"`), a hand with no category, deletions 〚…〛, an abbreviation symbol `((ἔτους))`, orig ≠ reg spellings |
| `documentary/upz/upz.1.49.xml` | 1 | a one-sided date (`date_not_before=""`), an editorial addition `<…>`, a petition |
| `documentary/o.claud/o.claud.2.236.xml` | 4 | an ostracon from the Eastern Desert: lost stretches `[_.?]`, `_.N`, surplus letters `{…}`, the split-word marks ⧙⧘ |
| `documentary/p.cair.zen/p.cair.zen.1.59085.xml` | 4 | an empty `place_name`, a Zenon-archive order dated −257 |
