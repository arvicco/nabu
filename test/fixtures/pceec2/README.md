# pceec2 fixtures — the Parsed Corpus of Early English Correspondence, 2nd ed.

Members of the LLDS deposit 2589 (Oxford Text Archive), Version 1.1 zip
`pceec2-main.zip` (https://llds.ling-phil.ox.ac.uk/llds/xmlui/bitstream/handle/20.500.14106/2589/pceec2-main.zip?sequence=3&isAllowed=y,
28,501,803 bytes, sha256
`1b86a3b1670291df7a4b8b827aeaa51abfb5b907fad0145d4d26ff4977dd8e66`,
Last-Modified 2026-11-06), downloaded **2026-11-29** without login. The
zip's single top directory `pceec2-main/` maps onto `tree/` (ZipFetch
unwraps it; `tree/` keeps the upstream README.rst apart from this file).
Every kept byte is verbatim; a trimmed .lem keeps the file head (the
CODE blocks before the first `<Q_…>` block) plus whole letters (a letter
= from its `<Q_…>` block to the next).

## License

The LLDS record: "This item is Publicly Available and licensed under:
Creative Commons - Attribution-NonCommercial-ShareAlike 4.0 International
(CC BY-NC-SA 4.0)" → class **nc**. The zip's own `LICENSE.rst` (pinned
whole) says instead "The files in this repository are distributed under
the same license as the 2006 release:" with a link to the 2006 PCEEC
record (handle 20.500.14106/2510, Oxford Text Archive academic-use
terms). The deposit record is the explicit statement for this deposit and
is followed; the conflict is recorded in the adapter. nc content may sit
in the public fixtures (attributed here and in the adapter's credit).

## Upstream's delivery grains (census of the whole zip)

| grain | what | verdict |
|---|---|---|
| `data/lemmatized/*.lem` (84) | the parsed letter collections with fused `form#lemma` leaves and a `(METADATA (AUTHOR …) (RECIPIENT …) (LETTER …))` record on every tree | **ACCEPTED — the document grain is the LETTER**: each file cuts at its `<Q_…>` blocks (4,969 letters; every tree's LETTER field names its segment's `<L_…>` code) |
| `data/aif_2026_11_03.csv` | the associated information file, one row per letter (titles and roles of the correspondents) | **MINED**, never a document — pinned trimmed |
| `data/parsed/*.psd` (84) | the same trees without lemmas (7 files a few corrections behind) | **REJECTED, skipped by rule** — specimen `data/parsed/henslo.psd` (whole) |
| `docs/` (10 .html + caution.GIF) | the corpus documentation | **skipped by rule** — specimens `docs/metadata.html`, `docs/file_format.html` (whole) |
| `README.rst`, `LICENSE.rst` | readme and licence | read for the manifest, **skipped by rule** — both pinned whole |
| `.gitattributes`, `.gitignore`, `.DS_Store` ×3 | repo and Finder housekeeping | **skipped by rule** — not pinned (in a git checkout they would act on this repo; the test writes stand-ins) |

Reconciliation: 84 accepted + 1 mined + 102 skipped by rule = the 187
members, 0 unrecognized. The LLDS record: "84 texts, 166 mb, 2,159,132
words". The CSV has 4,970 rows for the 4,969 letters: KNYVETT_045 has a
row and no letter (knyvett.lem ends at KNYVETT_044); MORE_03 is the
CSV's spelling of MORE_033.

Whole-zip dry parse through the adapter (2026-11-29): **4,969 documents
(3,960 en, 1,009 enm) / 105,382 passages, 0 errors, 0 set aside**;
2,382,506 word and punctuation tokens (2,031,341 lemmatized), 205,070
empty categories, 16,806 code-lane markers; ~18 s.

## Files (paths under `tree/`)

| fixture | whole? | kept | exercises |
|---|---|---|---|
| `README.rst`, `LICENSE.rst` | whole | — | the citation; the conflicting licence line |
| `data/lemmatized/henslo.lem` | whole (23 KB) | head + HENSLO_001–003 | three letters of one file; decade dates (`1600S`); superscripts (`M=r=#NA`); `@` splits |
| `data/lemmatized/signet.lem` | trimmed (1 of 93 letters) | head + SIGNET_003 | an M3 letter (1417, Middle English); `+t` thorn codes |
| `data/lemmatized/stonor.lem` | trimmed (1 of 129) | head + STONOR_119 | an M4 letter (1482); tree IDs with two commas (`STONOR,II,…`) |
| `data/lemmatized/bacon.lem` | trimmed (2 of 380) | head + BACON_001, BACON_002 | a dated (`1569`) and a conjectural (`1569?`) letter; two-comma IDs (`BACON,I,7.001.5`); `$` emendations |
| `data/lemmatized/cliffo.lem` | trimmed (1 of 75) | head + CLIFFO_053 | an uncertain decade (`1530S?`) |
| `data/lemmatized/plumpto.lem` | trimmed (1 of 118) | head + PLUMPTO_074 | a tree without its METADATA node inside a letter (1501) |
| `data/lemmatized/more.lem` | trimmed (1 of 45) | head + MORE_033 | `<paren>` / `<$$paren>` punctuation; the CSV row spelled MORE_03 |
| `data/parsed/henslo.psd` | whole | — | the rejected unlemmatized grain |
| `data/aif_2026_11_03.csv` | trimmed | header + the rows of the ten letters above (MORE_033's spelled MORE_03) + KNYVETT_045 (the row without a letter), in upstream order | the CSV join and its aliases |
| `docs/metadata.html`, `docs/file_format.html` | whole | — | the documentation grain |
