# nivkh-corpus fixtures — the Nivkh corpus of Moscow State University

Retrieved 2026-12-23: release `data-v3` (published 2026-12-13) of
github.com/lunadunkel/NivkhCorpus, asset
https://github.com/lunadunkel/NivkhCorpus/releases/download/data-v3/data.zip
(1,180,816 B, sha256 `c27155a7ab0d9bd23a8cf38e18ed54bb4296e941ff3b788baadd843edcd6be1d`,
the adapter's pin). Earlier releases: data-v2 (2026-10-05), data-v1 (2026-07-09).
Site: https://corpora.rcc.msu.ru/nivkh (about page: "корпус включает 34 текста
разных авторов, составляющих 1 941 предложение и 11 010 токенов").

License: the repository's `LICENSE`, "MIT License / Copyright (c) 2025–2026
NivkhCorpus contributors". The data carry no separate statement; taken as stated.

## Delivery grains (everything the zip serves)

- `nivkh/<file>.json` — ACCEPTED: 34 texts, each a JSON array of sentence
  objects (6-space indented). Document = text, passage = sentence.
- `nivkh/corpus_stats.json` — the corpus's own counts (34 texts, 1,941 sentences,
  11,010 tokens) and per-text metadata: no document; kept trimmed to the three
  fixture texts plus the totals.
- `karaim/` (3 texts + stats) and `khwarshi/` (1 text + stats) — REJECTED: the
  platform's Karaim and Khwarshi corpora riding the same release. Specimens:
  `karaim/Martyshka.json` and `khwarshi/kanatohodetz.json`, first sentence each.
- `.DS_Store` — packaging debris.

## Kept texts

Trims keep whole sentence records, re-serialized with upstream's own layout
(`json.dumps(…, ensure_ascii=False, indent=6)` reproduces the release bytes
exactly for every file).

- `a488_sng.json` — whole (3 sentences): Sangi's "О сотворении мира", Sakhalin,
  1989; no Nivkh title (title_n empty).
- `nd_350.json` — sentences 1–2 of 11: a 2022 newspaper greeting (Публицистика);
  the second has the merged id "2-3".
- `26_shrsh.json` — sentence records 61, 62, 63 and 127 of 287 (file positions):
  ids 75, 74, 75 (upstream repeats six ids in this text) and id 158, whose Nivkh
  line is empty (Russian "А?") — skipped by rule; token "ға" carries upstream's
  "None" lemma, translation and tag.

## Upstream count reconciliation

corpus_stats.json: 34 texts, 1,941 sentences, 11,010 tokens. Full dry parse
2026-12-23: 34 documents, 1,940 passages (the empty-line sentence skipped),
11,019 token rows (10,592 with a lemma), 0 errors; 2 grains skipped by rule.
