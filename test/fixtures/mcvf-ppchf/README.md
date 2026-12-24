# mcvf-ppchf fixtures — MCVF 2.0 and the Penn-BFM Parsed Corpus of Historical French

Real files from `github.com/beatrice57/mcvf-plus-ppchf` (curated by Beatrice
Santorini), retrieved **2026-12-24** at main
`9ee148c0d2c326e1d0f7d07e5246de84c10f08c3` (2026-06-14, the last push).

## License (verbatim, in-repo `LICENSE.rst`; the README and all three corpus READMEs repeat it)

> The files in this repository are distributed under Creative
> Commons License Attribution-NonCommercial-ShareAlike 4.0 International
> CC BY-NC-SA 4.0 (<https://creativecommons.org/licenses/by-nc-sa/4.0/>).

GitHub's license field reads "Other" (NOASSERTION) — the in-file grant
governs → class **nc**. Citations (the corpus READMEs): Martineau, Hirschbühler,
Kroch & Morin, eds. 2021, MCVF Corpus, parsed, version 2.0; Kroch & Santorini,
eds. 2021, Penn-BFM Parsed Corpus of Historical French, version 1.0.

## Upstream's delivery grains (census of the whole repo tree at 9ee148c0)

| grain | what | verdict |
|---|---|---|
| `data/MCVF_2.0_2021/parsed-files/*.psd` | **28 parsed files** (27 MCVF texts — Froissart in eight volumes — and a revised copy of the Penn-keyed Cassidorus) | **ACCEPTED — the document grain** (one document per file, one passage per tree with an ID) |
| `data/PPCHF_1.0_2021/parsed-files/*-penn-*.psd` | **13 parsed files** keyed at Penn | **ACCEPTED**, except `127x-cassidorus-penn-p.psd`, the same text as the MCVF directory's later-revised copy → **skipped by rule** (specimen: the trimmed head of both copies) |
| `data/PPCHF_1.0_2021/parsed-files/*-bfm-*.psd` | **25 parsed files** over the Base de français médiéval's online editions, BFM text ids kept in the file names | **SKIPPED BY RULE, ALIGNED** — every one is held as `urn:nabu:bfm:<id>` (all 25 checked against `canonical/bfm/xml/`); specimen `0842-strasbBfm-bfm-p.psd` (whole, 3,329 B) |
| `doc/sources/{mcvf,penn,bfm}_sources_contents.html` | the per-text source record (Filename / Edition / Date of composition / Base manuscript or Base edition / Date of manuscript / Notes / Number of words) — one record names Froissart's eight volumes as a range | **MINED** (fetched, never a document) |
| `doc/sources/` frames, lists, index, references, filename-conventions | navigation and the file-name convention page | fetched with the cone, never read |
| `data/MCVF_1.0_2009/` | the 2009 release on three CDs: XML-annotated texts, POS-tagged `.pdd`, parsed `.psd` (incl. the three Classical texts 2.0 dropped) | **REJECTED** (superseded by the revised 2.0); outside the sparse cone; specimens `README_MCVF_1.0_2009.rst` (whole) and the Gendron parsed file (trim) |
| `doc/annotation-french/` | the annotation manual (POS, syntax, splitting, known issues) | **REJECTED** (documentation); outside the cone; specimen `known-issues.html` (whole) |
| `.DS_Store`, `.Rhistory`, `.gitignore`, `.gitattributes` | upstream's litter, at the root and in `data/`, `doc/` (none inside `parsed-files/`) | outside the cone; a `.DS_Store` inside `parsed-files/` would be skipped by rule (the test writes one) |

Reconciliation: 66 parsed files (28 + 38) → **40 documents** + **26 skipped by
rule** (25 `-bfm-` + the second Cassidorus copy). Upstream advertises MCVF
"843,427 words" (the 2.0 README repeats the 1.0 figure; 2.0 dropped three
texts) and PPCHF "762,814 words", "323,040 words (42%) … entered at Penn, and
the remaining 439,774 (58%) come from online editions published by the …
BFM" — the Penn-keyed share is what this source mints from PPCHF.

## Files

| fixture | whole? | exercises |
|---|---|---|
| `data/MCVF_2.0_2021/parsed-files/1194-chievres-mcvf-p.psd` | TRIM — forms 0–12, 50 | `[1].4` bracketed page ids; `(PONFP EOS)` silent leaf; fro 1194 |
| `…/122x-aucassin-mcvf-m.psd` | TRIM — forms 0–10, 171 | the "x" decade date; `1_verse` / `2_prose` ids; `C' EST` elision glue; `u@ @0` added zero; form `m` |
| `…/127x-cassidorus-penn-p.psd` (MCVF dir) | TRIM — forms 0–10 | the copy read for the duplicated stem |
| `…/1369-froissart-1-mcvf-p.psd` | TRIM — forms 0–16 | the shared "A, ... B" record; fro by the registry band (1369) |
| `…/146x-cnna-mcvf-p.psd` | TRIM — forms 0–30, 1021, 10421 | frm; `puis=que` unification; a `(CODE <paren>)` marker |
| `…/158x-valois-autograph-mcvf-p.psd` | TRIM — forms 0–20, 42 | `m#` / `n#` (the missing apostrophe); `(PON <paren>)`; TEI-like CODE leaves |
| `data/PPCHF_1.0_2021/parsed-files/0842-strasbBfm-bfm-p.psd` | whole | the rejected-and-aligned `-bfm-` grain |
| `…/0980-leger-penn-v.psd` | TRIM — forms 0–12 | `I.5` roman-numeral ids; form `v`; date 0980 |
| `…/127x-cassidorus-penn-p.psd` (PPCHF dir) | TRIM — forms 0–10 | the second copy, skipped by rule |
| `…/1527-bayart-penn-p.psd` | TRIM — forms 0–12 | frm 1527; `trouverra - il` hyphen closing up; `Base edition` |
| `doc/sources/*_sources_contents.html` | TRIM — page head + the fixtures' records | the mined records (entities, commented-out Form lines, BFM catalogue links) |
| `data/MCVF_1.0_2009/…/Gendron/gendron.psd` | TRIM — forms 0–10 | the rejected 1.0 grain (XML-tag CODE leaves) |
| `doc/annotation-french/known-issues.html` | whole | the rejected manual grain |
| `LICENSE.rst`, `README.rst`, `data/*/README_*.rst` | whole | the grant, citations, the 1.0 → 2.0 file-name map |

Trims keep whole top-level forms (or whole source records), byte-verbatim,
rejoined by one blank line.

Source shas (whole upstream files, before any trim):

```
10b6f5ba8297820c8b171cf92a1c50bee5f512083a45e90e40e086b9611c0365  data/MCVF_2.0_2021/parsed-files/1194-chievres-mcvf-p.psd
cb7b574f30a75c2bafa612bdddd1d1fd22283b3a85056ea5c18f4d7ec53ffc71  data/MCVF_2.0_2021/parsed-files/122x-aucassin-mcvf-m.psd
84a8a8658dabaaab95ddf635be2281062609ac95a8f75dd630a51c1a690a5903  data/MCVF_2.0_2021/parsed-files/127x-cassidorus-penn-p.psd
6f30e31ad44f8cfdc12d28c8038527235ffad89174daf1f128f064bde7794909  data/MCVF_2.0_2021/parsed-files/1369-froissart-1-mcvf-p.psd
2adec2db2d1abcf632deb5d553a43b7aaa70db82937c4ac044af08de16fa1470  data/MCVF_2.0_2021/parsed-files/146x-cnna-mcvf-p.psd
db7a85de73c57b1d7a07a0ea0e387a980194198f7630ab2ca2f3757f5b1c64df  data/MCVF_2.0_2021/parsed-files/158x-valois-autograph-mcvf-p.psd
120b4fd92845e8ebf91db8e29a0ccd0c3f51ce20c20dd3b9e79a9a6ad969ae86  data/PPCHF_1.0_2021/parsed-files/0842-strasbBfm-bfm-p.psd
9a7c3b80f3abd172201df4d728bff2cd01c8b431f2c9da050a89b78dca60f549  data/PPCHF_1.0_2021/parsed-files/0980-leger-penn-v.psd
ba141e9cc9727a2152250e9ace01e4044f81084102b3c6cbb4af7151f640f2dc  data/PPCHF_1.0_2021/parsed-files/127x-cassidorus-penn-p.psd
8a5309ccdaa39e130e23c5a1d17e8e5c1d5ba68c8e2645cc21f90471570d9122  data/PPCHF_1.0_2021/parsed-files/1527-bayart-penn-p.psd
f5771c4c8717979f6cf9750d2f688c57c59be1ad73c6aed639710c92379ddc2c  data/MCVF_1.0_2009/3. Corpus MCVF annoté syntaxiquement/3. Français classique/Gendron/gendron.psd
4f90277106f41f129163606599070babfff33f2d390007df5e8c9e779e35d7fa  doc/sources/bfm_sources_contents.html
12dbc34992a15f65d376a08f95db9a05f7fd1aaf6ffd926032db9e8d90a97b1f  doc/sources/mcvf_sources_contents.html
569397b8663b1bb483c733011ac97cd70c300b66e80b113709e652a5fd2e4be7  doc/sources/penn_sources_contents.html
889f0e43d67b9f27c9072e86e9412c0fa30e55020e58646f9bf1c47b496799e0  doc/annotation-french/known-issues.html
49a598e98d047ee3d4457dc3c37b8f596077e3df53c0bd92a31289103f37e10a  LICENSE.rst
4a8819a8815b0079e5ee5d2cb7af635c737013d91e2ecacaa117e7c3cc343efe  README.rst
95932534ac0fd6f7adc38f4635e4cfe8cd10a9a0190dc9eafc774c0b5c6ff191  data/MCVF_1.0_2009/README_MCVF_1.0_2009.rst
55bcab29df4a0c1c404c758d79e3ba5192d21887d6f8e3cf19fc3ef6c60b5487  data/MCVF_2.0_2021/README_MCVF_2.0_2021.rst
a1cbb8040a81da1194da667520a07dd981909eba52aef64c50b97d0078c3c211  data/PPCHF_1.0_2021/README_PPCHF_1.0_2021.rst
```
