# arukh fixtures

Trimmed REAL sample of the Open Seforim Sefer he-Arukh,
https://github.com/openseforim/arukh (main, commit 70485823, read
2026-12-26). Licence: "Texts and translation: CC BY-SA 4.0." (README,
verbatim).

## Delivery grains

- `data/he/part-NN.he.txt` — Nathan's Hebrew in Kohut's text, one part of
  about ten pages of Kohut each (298 parts), one paragraph per entry, the
  headword in `<<…>>`, `{page:lNNNN}` marking the scan leaf, `‹…›` Kohut's
  references. TAKEN: one entry per headword paragraph.
- `data/en/part-NN.en.txt` — the English translation, paragraph for
  paragraph; `data/en/part-NN.notes.json` — the ⚠-notes it cites. Read
  into each entry's body.
- Paragraphs without a headword — the letter heading (`# אות …`), the
  closing rhyme of a letter, the closing poems (part 298) — SKIPPED BY
  RULE, counted. Pinned: the letter heading of ו (part 1) and the closing
  rhyme of ח (part 27).
- Not fetched (the sparse cone): `docs/scans/` (page images), `data/seg/`
  (sentence alignment), `data/sefaria/` (row map), `data/sources/`,
  `data/pages.json`, the review notes, the scripts.

## Cut

- `data/he/part-01.he.txt`, `data/en/part-01.en.txt` — paragraphs 1–4 of
  part 1 (the heading of ו and the entries ואלי, ואני, וה), whole
  paragraphs verbatim; `data/en/part-01.notes.json` — the notes 1–3 they
  cite.
- `data/he/part-27.he.txt`, `data/en/part-27.en.txt` — paragraphs 20–21
  of part 27 (the entry חתר and the closing rhyme of ח);
  `data/en/part-27.notes.json` — note 5, the one it cites.

Paragraphs are re-joined with one blank line; the text of each is
verbatim. Refresh: re-cut the same paragraphs from the repository.
