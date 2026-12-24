# prakrit-lexicons fixtures

Trimmed real sample of Andrew Ollett's Prakrit Lexicons repository for the
`prakrit-lexicons` adapter tests.

- Retrieved: 2026-12-24
- Upstream: https://github.com/aso2101/prakrit_lexicons (git, HEAD
  625630477cf690ddd15b1c07b36f9f9cad10575e, 2026-05-25; ~3.8 MB)
- Licence, the repository README verbatim: "The texts are made available
  under a [CC 4.0 BY-SA license](https://creativecommons.org/licenses/by-sa/4.0/)
  license unless stated otherwise." No file states otherwise. Bollée's
  glossary files reached Ollett from Thomas Oberlies (README).

## Delivery grains upstream serves

| File | What it is | Taken? |
|---|---|---|
| `Bollée-…-Glossary/EditedGlossary-Brhatkalpabhasya.txt` | Bollée's whole Bṛhatkalpabhāṣya glossary (1998) mid-way through conversion from LaTeX to CSV rows — 6,423 lines | **taken** (`bollee-bkbh`), row-shaped lines only |
| `Trivikrama-…/trivikrama-words.txt` + `trivikrama-dēśyā-ISO.csv` | Trivikrama's dēśya words, 847 serials, joined by serial to their DNM references and variants | **taken** (`trivikrama-desya`) |
| `Bollée-…/Brhatkalpabhasya_Glossary_a.csv` | the letter a alone, the same rows the EditedGlossary file carries | skipped (specimen pinned) |
| `Bollée-…/Glossary-Brhatkalpabhasya.txt` | Bollée's LaTeX source before conversion | skipped (not pinned: the same lines unconverted) |
| `Bollée-…/{Abbreviations,Bibliography,Prefatory,SanskritWords}-Brhatkalpabhasya.txt` | the book's apparatus | skipped (Abbreviations pinned) |
| `Hēmacandra-Dēśināmamālā/dēśīnāmamālā.xml` | the Dēśīnāmamālā as running TEI (verses and commentary, no entry markup); held already as prakrit-texts `DēNāMā` | skipped (header pinned) |
| `Dhanapāla-Pāiyalacchī/pāiyalacchī.txt` | the Pāiyalacchī as running verse; held already as prakrit-texts `PāiLaNā` | skipped (head pinned) |
| `Trivikrama-…/trivikrama-overflow.txt` | the tatsama/tadbhava words Vaidya prints apart, as prose | skipped (pinned whole) |
| `Trivikrama-…/trivikrama-dēśyāḥ.txt` | Ollett's first, unfinished keying of the list | skipped (not pinned: superseded by the words file) |
| `Trivikrama-…/trivikrama-dēśyāḥ.pdf` | the scan (3.2 MB) | skipped (not pinned: a binary scan) |

The tabular forms of the Dēśīnāmamālā and Pāiyalacchī that the README
mentions are Google Sheets outside the repository; they are not fetched.

## The trims (byte-verbatim lines, upstream order)

- `EditedGlossary-Brhatkalpabhasya.txt`: lines 1–13 (the malformed header
  `"LEMMA","CROSS-REFERENCE,""DICTIONARIES",…`, a blank, the first rows of
  a, including a `see` row), 114–115 (accha twice), 238 (a `see next`
  row), 316 (`"antaga",""  {\em antaka}\ …` — quoting broken, unread),
  652–655 (a footnote row; ¹āiṭṭha / ²āiṭṭha homographs), 687 (`-āe …`,
  unconverted, unread), 728 (quoting broken, unread), 879, 881, 884 (a
  root head, a LaTeX comment, an unconverted verb root — all unread),
  5326–5328 (vāha three times), 6421–6423 (the end of file). 32 lines:
  24 read rows, 6 unread lines, header, blank.
- `trivikrama-words.txt` and `trivikrama-dēśyā-ISO.csv`: the same 34
  serials from each — 1–25, 30 (the hand-spaced CSV row), 461, 462, 462A
  (Vaidya's inserted serial), 842–846 (the end; 843 is a two-field CSV
  row).

## Whole-file census (2026-12-24)

- EditedGlossary: 6,423 lines = 1 header + 89 blank + 5,085 read rows +
  1,248 unread lines (3 LaTeX comments, 21 rows whose quoting broke, the
  rest not yet converted — verb roots in capitals, suffixes, prose).
  Read rows by field count: 2 ×123 (121 of them `see …`), 3 ×2, 4 ×28,
  5 ×24, 6 ×4, 7 ×1,744, 8 ×2,351, 9 ×689, 10 ×117, 11 ×3. The fifth
  field (etymology) is the Sanskrit equivalent, `ts.` or `[d.]` in 4,265
  of the 4,932 rows that reach it. Nine rows repeat an earlier printed
  lemma and take a positional id (`vāha:2`); 94 headwords are shared once
  the homograph superscripts are set aside.
- Trivikrama: 847 lines in each file, serials 1–846 plus 462A, identical
  serial sets; 602 words carry a Sanskrit gloss, 245 do not; five CSV
  rows carry two fields only.

Expected first sync: `bollee-bkbh` 5,085 entries, `trivikrama-desya` 847.
