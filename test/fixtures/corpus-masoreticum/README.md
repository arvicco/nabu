# corpus-masoreticum fixture

Retrieved 2026-12-28 from Zenodo record 25022112 (version 1.0.0, published
2026-12-09): "Masorah notes from Corpus Masoreticum (BIMA) with German
working translations", Igor Mendel Itkin; the Hebrew transcriptions are
Corpus Masoreticum's (Heidelberg Center for Jewish Studies), BIMA snapshot
of 2026-11-24. Licence field `cc-by-sa-4.0`; `LICENSE.md` (here, whole)
states CC BY-SA 4.0 for the transcriptions, the German translations and
the word references.

- URL: https://zenodo.org/api/records/25022112/files/mitkin89/masora-1.0.0.zip/content
- Upstream zip: 52,144,533 bytes, md5 73a42582430e2d904adeb71a15c26e28 (the
  record's own checksum), sha256
  d7553ef458c048225abb567f7402e7d3787241d3d2075d48ee38a8b4f8ca0712; one top
  folder `mitkin89-masora-5dc0e3d/`, which maps onto this directory.
- `README.upstream.md` is the zip's README.md, whole (renamed so this file
  can describe the fixture; the adapter does not read it).

## Delivery grains

| Grain | Whole deposit | Taken? |
|---|---:|---|
| `data/manuscripts/<ms>.json` | 18 files, 1,550 pages | **the document**, one per manuscript |
| contexts `mp` / `mm` / `mf` | 16,829 · 10,147 · 9 | **the passage**, one per note (26,969 with a transcribed reading) |
| Masorah contexts without a reading | 16 | skipped by rule (specimen: Berlin fol. 1213, page `34v [78]`) |
| contexts `BibleText` | 1,279 | skipped by rule — the page's main text, not a note (specimen: every kept page) |
| contexts `uncategorized` | 1,313 | skipped by rule (specimens: BnF Hébreu 5 `2v`, Vat. ebr. 14 `235v`) |
| contexts `gl` (glosses) | 241 | skipped by rule (specimen: BnF Hébreu 5 `2v`) |
| contexts `sn` | 25 | skipped by rule (specimen: Vat. ebr. 14 `4r`) |
| contexts `cm` | 2 | skipped by rule (specimen: Vat. ebr. 14 `235v`) |
| `data/translations-de/<ms>.json` | 26,969 notes | annotations of the notes (German working translation) |
| `reports/word-links-audit.json` | 26,969 rows | read: each note's target verses and the match verdict |
| `data/word-links.json` | 604 notes · 10,042 cited notes | read: word indexes in the Westminster Leningrad Codex |
| `data/notes.tsv` | one row per reading | skipped by rule — the same notes flattened (specimen: six rows) |
| `data/index.json` | catalogue | skipped by rule — the catalogue of the same pages (specimen: trimmed) |
| `reports/citation-audit.json`, `reports/import-report.json` | — | skipped by rule — audits and hashes (specimens: trimmed) |
| `scripts/` | 8 files | skipped by rule — build code, MIT (specimen: `scripts/validate.cjs`) |
| `manifest.json`, `CITATION.cff`, `LICENSE.md` | — | not read (kept whole; the zip's `.zenodo.json` is not kept) |

## The trim

Four manuscripts, six pages, every context on them (148): BnF Hébreu 5,
page `2v` (Genesis 1; the Masora magna on בראשית, "הׄ גׄ מנׄ ראשי פסוׄ",
and the Masora parva on מרחפת, "לׄ"); Berlin Ms. or. fol. 1213, pages
`34r [77]` and `34v [78]` (Exodus 2–3); Vat. ebr. 14, pages `4r` and
`235v`; Vienna Cod. Hebr. 16, page `Fol 225 v` (six Masora finalis notes).
`translations-de/` keeps the notes of those pages; `word-links-audit.json`
and `word-links.json` keep the rows and entries of those notes (the
`source.manuscripts` list cut to two entries); the specimens of the
skipped files are cut as the table says. Values are upstream's byte for
byte; the JSON files were re-serialized with one-space indentation (the
deposit's own layout for all but the reports, which upstream writes
compact). `manifest.json` lists the hashes of the WHOLE files, which the
trimmed copies do not match.
