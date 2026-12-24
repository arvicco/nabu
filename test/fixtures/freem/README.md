# FreEM LPM fixtures

- **Upstream:** the git repository `github.com/FreEM-corpora/FreEMlpm` — "FreEM LPM (Lemmas, POS,
  Morphology). Linguistically annotated corpora of modern French (16-18th c.)", Simon Gabay, Thibault
  Clérice, Matthias Gille Levenson, Jean-Baptiste Camps, Jean-Baptiste Tanguy (Zenodo
  10.5281/zenodo.6481300; the successor of e-ditiones/LEM17). Default branch `master`, HEAD
  `69c4db15ad31d40f836747d8163c9623874c4613` (committed 2026-09-10).
- **Retrieved:** 2026-12-24. Every data file is a Git LFS object: the payloads come from
  `https://media.githubusercontent.com/media/FreEM-corpora/FreEMlpm/master/Data/<path>` (no login),
  the pointer files from `https://raw.githubusercontent.com/FreEM-corpora/FreEMlpm/master/<path>`.
  The census below read the tree listing, every pointer, the whole of `presto_max_v7.1.txt` (one
  streamed pass recording only marker rows, header rows and counts), and the whole of
  `cornmol_gold_v2.tsv` and `presto_gold_v2.tsv`.
- **Licence:** README "Licences", verbatim: "Our work is licensed under a Creative Commons Attribution
  4.0 International Licence" (the link goes to by-sa/4.0, the badge is by/4.0) and "_Presto_ and
  _LGeRM_ data are licensed under a Creative Commons Attribution 4.0 International Licence" (the link
  and the badge are by-nc-sa/4.0); `CITATION.cff`: "license: cc-by-nc-sa-4.0". The Presto files
  (presto_max, presto_gold) and CornMol (Théâtre Classique's CC BY-NC-SA text) are redistributed here
  under CC BY-NC-SA 4.0, the SETAF and Gallicorpora files under CC BY 4.0, with this attribution.
- **Layout:** mirrors the repository tree (the adapter's workdir is the sparse clone), so `discover`
  scans this directory as-is. This README stands where upstream's README.md stands.

## Delivery grains in the repository — and which the adapter takes

| Grain | Where | Taken? |
|---|---|---|
| Presto's 16th–18th-c. texts, corrected lemmas, automatic POS, named entities with Wikidata ids; one stream, a text opened by a marker row `<year>_<Author>_<Work>.tsv xxx XXX`, sentences as blank-line blocks | `Data/presto_max/presto_max_v7.1.txt` (112,752,576 B) | **TAKEN** — 34 marked texts + 1 unmarked (a bare header row opens the Encyclopédie inside the last marked text) = 35 documents; silver |
| Earlier rounds of the same | `Data/presto_max/presto_max.tsv` … `presto_max_v7.txt` (13 pointers) | **REJECTED by rule** (superseded); specimen `presto_max_v7.txt` (the pointer) |
| CornMol, gold excerpts of 41 comedies, three per play (`<PLAY>_TRAIN`, `_DEV`, `_TEST` marker rows) | `Data/cornMol/cornmol_gold_v2.tsv` | **TAKEN** — one document per play (41), alignment witnesses of the held theatre-classique plays |
| The earlier CornMol | `Data/cornMol/cornMol_gold.tsv` | **REJECTED by rule** (superseded); specimen (the pointer) |
| Presto's gold training excerpts in CATTEX | `Data/presto_gold/presto_gold_v2.tsv` | **TAKEN** — one document (no boundaries upstream) |
| The earlier presto_gold | `Data/presto_gold/presto_gold.tsv` | **REJECTED by rule** (superseded); specimen (the pointer) |
| SETAF 16th-c. pamphlets, gold | `Data/setaf/*_gold.tsv` (8) | **TAKEN** — one document each |
| Gallica prints, 15th–18th c. | `Data/Gallicorpora/gallicorpora-<century>-<ark>.tsv` (18) | **TAKEN** — one document each; silver (no correction status stated) |
| Frantext open data, automatic tags, 19th–20th c. | `Data/frantext_oa/*.xml.tab` (32) | **REJECTED by rule**; specimen `L233.xml.tab` (trimmed) |
| Out-of-domain test sets, 16th–20th c., normalised and original | `Data_outOfDomain/**/*.tsv` (200) | **REJECTED by rule**; specimen `AUBIGNAC_PUCELLE_1642.tsv` (the pointer) |
| Lexica, trained models, scripts, images, NER notes | `Authority_list/`, `Models/`, `scripts/`, `script_corr_lemma/`, `images/`, `Data/NOTES.md` | not a text grain — not counted |

Upstream's own count: none (the project site gives "7.26M" lemmatised tokens over all FreEM corpora).
Reconciliation: 35 + 41 + 1 + 8 + 18 = 103 documents; presto_max holds 4,714,485 token rows and
141,416 blank lines (34 marker rows, 37 header rows).

## Files

| file | why this one |
|---|---|
| `Data/presto_max/presto_max_v7.1.txt` | Trimmed (manifest.yml): the file's own header row before the first marker; Flores 1536 (entities with a Wikidata id: Boccace Q1402); Léry 1578, upstream's stub of 19 tokens and three stray words, whole; Montaigne's opening; the bare header row that opens the unmarked Encyclopédie. |
| `Data/cornMol/cornmol_gold_v2.tsv` | Trimmed: La Suivante and Tartuffe, each excerpt's marker and opening — the first marker's POS is `OUT`, the later ones `PONfrt`. |
| `Data/presto_gold/presto_gold_v2.tsv` | Trimmed: five sentences, a `@card` placeholder lemma. |
| `Data/setaf/CRRPV19_Faictz_gold.tsv` | Whole: a leading pilcrow tagged PONfrt, a last run without strong punctuation, `PERS.=6`. |
| `Data/Gallicorpora/gallicorpora-15-bpt6k10516302.tsv`, `…-18-btv1b8613380t.tsv` | Trimmed: CRLF rows; a 15th-c. print (Middle French) with `@latin`/`OUT` Latin rows and combining tildes; an 18th-c. print. |
| `Data/presto_max/presto_max_v7.txt`, `Data/cornMol/cornMol_gold.tsv`, `Data/presto_gold/presto_gold.tsv` | Whole: the superseded versions' LFS pointers, as the clone holds them. |
| `Data/frantext_oa/L233.xml.tab`, `Data_outOfDomain/…/AUBIGNAC_PUCELLE_1642.tsv` | Rejected-grain specimens. |

Untrimmed files are byte-identical copies of upstream's.
