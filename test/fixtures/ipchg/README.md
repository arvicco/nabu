# ipchg fixtures — the Indiana Parsed Corpus of Historical (High) German

Real files from `github.com/cdsapp/IPCHG-Corpus`, retrieved **2026-11-29**
at main `41db43ac4217fd7370dec5f495b6a7eb5783774e` (2026-09-18), under
`tree/` at their repo paths (the repo root's own README.md would collide
with this one). Every kept byte is verbatim; trimmed files keep whole
top-level blocks (a block = from a line opening "(" in column 0 to the
next such line), listed below by their position in the upstream file
(0-based) and tree ID.

## License (verbatim, in-repo `LICENSE.md`, pinned whole at `tree/LICENSE.md`)

> All texts are adapted from the ReM, ReF, and DTA corpora under Creative
> Commons attribution and share-alike licenses (CC BY-AT 4.0). […]
> Our versions of the texts are made available here under the same CC
> BY-AT 4.0 license. You are free to use the texts for any scientific or
> commercial purposes as long as you attribute to the Indiana Parsed Corpus
> of Historical (High) German and link to this website. If you redistribute
> the data you must make it available under the same license.

"CC BY-AT 4.0" is not a Creative Commons licence; the corpus page
(https://ipchg.iu.edu/corpus/licenses.html) links the label to
https://creativecommons.org/licenses/by-sa/4.0/deed.en → CC BY-SA 4.0,
class **attribution** (the house BY-SA class). Share-alike content may sit
in the public fixtures (attributed here).

## Upstream's delivery grains (census of the whole repo at 41db43ac)

| grain | what | verdict |
|---|---|---|
| `texts-{MHG,ENHG,NHG}/*.txt` (top level) | 146 Penn-bracketed texts, `<year>_<text>_<region>.ver<version>.txt` — 43 MHG (1050–1350), 57 ENHG (1350–1650), 46 NHG (1650–1950) | **ACCEPTED — the document grain** (one document per text, one passage per tree), except the one superseded duplicate below |
| `texts-NHG/1650_probstein_austria.ver0_7a.txt` | the same text as `texts-ENHG/1650_probstein_austria.ver0_7b.txt`, older annotation (same 487 trees) | **skipped by rule** (superseded; the highest version of a urn is the document) — specimen pinned |
| `texts-MHG/ver0_7a/*.txt` (15), `texts-ENHG/version0_7a/*.txt` (39) | superseded versions of texts whose current version sits one level up | **REJECTED, skipped by rule** — specimen `texts-MHG/ver0_7a/1150_schleizer_rheinfrk.ver0_7a.txt` |
| `README.md`, `LICENSE.md` | the version history and the licence | read for the manifest, **skipped by rule** — both pinned whole |

Reconciliation: 145 documents + 55 superseded + 2 documentation files =
the 202 files of the tree, 0 unrecognized. The corpus page
(https://ipchg.iu.edu/corpus/corpus_structure.html) plans about 167 texts
(43 MHG, 61 ENHG, 63 NHG); 43 + 56 + 46 are in the repo.

Whole-repo dry parse through the adapter (2026-11-29): **145 documents /
59,229 passages, 0 errors**; 1,458,257 word and punctuation tokens
(926,887 lemmatized), 86,998 empty categories, 116,450 code-lane markers;
1 tree set aside (1199_schleizer tree 34), 5 ID-less trees recorded,
1 stray text recorded, 5 repeated citations numbered; ~27 s.

## Files (paths under `tree/`)

| fixture | whole? | kept blocks | exercises |
|---|---|---|---|
| `LICENSE.md`, `README.md` | whole | — | the licence statement; the version history |
| `texts-MHG/1199_schleizer_rheinfrk.ver0_8.txt` | trimmed (13 of 198 blocks) | 0–3 (header), 4–7 (`…,1`–`,4`), 36–38 (`,33`–`,35`), 176 (`1199_Schleizer_Rel-psalms_Rheinfrk.,173`), 197 (`,194`) | block 37 (`,34`) closes one paren early and leaves its `(ID …)` outside the tree → set aside by rule; IDs naming 1150 against the file name's 1199 (`id_year`); two ID prefixes (`text_ids`) |
| `texts-MHG/1199_schlierbach_efranc.ver0_8.txt` | trimmed (7 of 36) | 0–3 (header), 4–6 (`,1`–`,3`) | the stray `1199_` before the first block → `stray_text` |
| `texts-MHG/1249_millstaetter_baden.ver0_8.txt` | trimmed (12 of 692) | 0–3, 4–6 (`,1`–`,3`), 10 (`,7`), 14 (`,11`), 25 (`,22`), 26 (no ID — the tree upstream numbered 23 lost its ID), 27 (`,24`) | fused `form=lemma`; the `_` no-lemma placeholder (`XX ma=_`); the word-internal `@` (`hâ@bên`); an ID-less content tree → `unidentified_trees` |
| `texts-ENHG/1557_moscovia_austria.ver0_8.txt` | trimmed (10 of 420) | 0–3, 4–6 (`,37`–`,39`), 12 (`,45a`), 13 (no ID), 14 (the lone `(ID …,45b)` block) | unlemmatized form-only leaves; `(META <,>)` on the code lane; an ID-less tree followed by its detached ID |
| `texts-ENHG/1650_probstein_austria.ver0_7b.txt` | trimmed (7 of 492) | 0–4 (header), 5–6 (`,15`–`,16`) | the ENHG copy of the duplicated text (the current version, 0_7b) |
| `texts-NHG/1650_probstein_austria.ver0_7a.txt` | trimmed (7 of 492) | 0–4, 5–6 | the superseded top-level duplicate (0_7a) |
| `texts-NHG/1846_DreiSommer.ver0_8.txt` | trimmed (9 of 392) | 0–3, 4–6 (`1856_DreiSommer_Travel_Bavaria.,16`–`,18`), 34 (`,46`), 310 (`,322`) | no region in the file name (the ID's `Bavaria`); IDs naming 1856 against 1846; `i@=in=in` (a form carrying `=`, split on the last); `i@=` + `@m` (a dangling `=`, the clitic join) |
| `texts-MHG/ver0_7a/1150_schleizer_rheinfrk.ver0_7a.txt` | trimmed (6 of 198) | 0–5 | a superseded version in a version directory |
