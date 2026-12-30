# cherokee-nt fixtures

Real upstream data from **getBible** (api.getbible.net), translation
`che1860` — "Cherokee New Testament (1860) with Sequoyah transliterated
forms", retrieved 2026-12-30 from <https://api.getbible.net/v2/che1860.json>
(HTTP 200, `Last-Modified: Fri, 11 Dec 2026 15:05:00 GMT`, 5,029,777 B,
sha1 `264a6ed5e60b6b857b71ba1bf1917cfa3c86d5bc` — the sha getBible's own
`/v2/translations.json` lists for che1860; sha256
`042b8801802460be98f612af72bee933b3b48b55c453904de84fb433d4e74f1c`).
The host's robots.txt carries content signals only, no disallow rule.

The file's own distribution fields, verbatim:

| Field | Value |
|---|---|
| `distribution_license` | `Public Domain` |
| `distribution_source` / `distribution_sourcetype` | `http://www.cherokeenewtestament.org/` / `OSIS` |
| `distribution_versification` | `KJV` |
| `distribution_version` / `_date` | `2.0` / `2021-04-12` (SWORD module history: 1.0 2009-07-01 from the source text of 2009-02-20; 1.1 language id; 1.2 OSIS headings; 2.0 rebuilt from the source text of 2020-08-31 "with minor changes to punctuation", transliterated forms added) |
| `distribution_about` | opens "Cherokee New Testament, originally published in 1860 by the American Bible Society." — kept whole as metadata `base_edition` |
| `lang` | `chr` |

Census of the whole file (2026-12-30): **27 books (nr 40–66) / 7,957
verses** — the KJV New Testament's count; every verse non-empty and NFC.
Every letter lies in U+13A0–U+13F4 (none from the Cherokee Supplement);
no Latin letter (the transliteration lives in the module's OSIS markup,
not in getBible's text). Punctuation beside the syllabary: 214 pairs of
square brackets (the print's supplied words), 48 pairs of parentheses,
ten "¯" before ᎠᎹ (Mark 9.49–50, Luke 14.34, Romans 8.23, James 3.12).
Every verse carries leading or trailing spaces (collapsed at parse, the
family rule).

The outside check: John 1:1 and Matthew 1:1 of the fixture equal the
source text of CherokeeNewTestament.org
(`reference/chr/cnt-chr-case-marked.txt` in
github.com/CherokeeLanguage/CherokeeNewTestament.org, CC0-1.0, read
2026-12-30) once that file's capital marks (U+0332 under a letter) are
removed.

## Delivery grains

getBible serves the same text at four grains; the adapter takes the
**translation** as its fetch unit and the **book** as its document:

| Grain | Endpoint | Taken? |
|---|---|---|
| translation | `/v2/che1860.json` (all 27 books + the distribution fields) | **fetched** — the one file the adapter downloads |
| book | `/v2/che1860/<nr>.json` | **the document grain**, carved from the translation file (one document per `books[]` entry); the per-book endpoint itself is rejected (same text, no distribution fields) — specimen `rejected-grains/64.json` (3 John) |
| chapter | `/v2/che1860/<nr>/<chapter>.json` | rejected — sub-document; specimen `rejected-grains/64/1.json` (3 John 1) |
| verse | inside every grain (`verses[]`) | **the passage grain** |

Also served, not text: `/v2/che1860/checksum.json` (per-book sha1s). The
rejected-grain specimens are counted by `discovery_skips` as skipped by
rule, never parsed. The same text is also published as the
CherokeeNewTestament.org repository's own files (CC0-1.0, case-marked
plain text and a `.bc` format) — not fetched: the getBible file is the
family the library already reads.

## Files

| File | Shape |
|---|---|
| `che1860.json` | TRIMMED at book boundaries — the whole-translation envelope (every top-level field verbatim) with three of 27 books: Matthew cut to chapter 1 (25 vv), John cut to chapter 1 (51 vv), 3 John whole (1 ch, 14 vv), in upstream order. Re-serialized with `JSON.pretty_generate(data, ascii_only: true) + "\n"`, which reproduces the whole upstream file byte for byte (verified), so each kept book is byte-identical to its upstream slice. |
| `rejected-grains/64.json` | verbatim — the per-book endpoint, 3 John |
| `rejected-grains/64/1.json` | verbatim — the per-chapter endpoint, 3 John 1 |

Text public domain (the American Bible Society's 1860 print; the
electronic edition is stated `Public Domain` by its distributor).
