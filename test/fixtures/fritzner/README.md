# fritzner fixture

Trimmed REAL excerpt of stscoundrel's machine-readable edition of Johan
Fritzner, *Ordbog over det gamle norske Sprog* (1867; 2nd ed.
1883–1896). Retrieved 2026-12-13 from
https://github.com/stscoundrel/old-norwegian-dictionary-builder (default
branch main, commit 86daa1f; the data file unchanged since 2022-01-12):

- `reader/resources/dictionary.txt` — 14,456,590 bytes, 42,022 lines,
  sha256 169c3a813ba0f4531cb5c33c6b16877de442d65399bb28c2d07b298b47eca1eb

Transcription provenance (who scanned, who OCRed or keyed the text) is
not stated upstream.

## Delivery grains

The repo is a Go program around ONE dataset:

- `reader/resources/dictionary.txt` — UTF-8 text, one entry per line as
  `headword|word class|definition` — **ACCEPTED** as the one dictionary
  document (each line an entry; a line without the three fields skips by
  rule inside the parse — 1 in the file, the stray page header "Side").
- `build/` — only a `.gitkeep`: the JSON/DSL/XML/Go/Rust/TypeScript
  outputs are generated, never committed.
- Go code, tests, module files — the program, not data.

No rejected data grain. Elsewhere, not fetched, all generated from this
file: the old-norwegian-dictionary npm package (`src/index.ts`, the data
hardcoded as a TypeScript module) and the norse-dictionaries-sqlite
repo's `old-norwegian-dictionary.json` (17,279,071 bytes, 42,021
records, committed 2024-03-25).

Reconciliation: 42,022 lines → 42,021 entries + 1 line skipped by rule;
the builder's own constant VALID_ENTRIES_IN_DICTIONARY = 42021; README:
"over 40 000 word definitions".

## Cut

`reader/resources/dictionary.txt`: the 7 lines at 0-based line numbers
0, 202, 203, 14077, 14649, 18347, 29944, byte-verbatim in upstream order
— -æri (the builder's "uten ordklasse" placeholder), the æ homograph
pair (adv / Interjection, the only two "æ" lines), heimr (the probe
word), hetta (a definition carrying a literal "|"), kafl? (the book's
"?" of an uncertain headword) and "Side" (the page-header line, the
skip-by-rule specimen).

## Refresh

Re-fetch the file from the repo's main branch and re-select the same
line numbers (verify the headwords match: the line order is the only
identity upstream carries).
