# gretil-lemmas fixtures — Oliver Hellwig's lemmas for GRETIL texts

Real files from github.com/OliverHellwig/sanskrit, retrieved **2026-12-25**
by a sparse clone pinned to commit `8aeed5a1343d0e48b64eb32af8c00e8c6eb29359`
(master, 2026-08-24); every file whole and byte-identical, e.g.

    https://raw.githubusercontent.com/OliverHellwig/sanskrit/8aeed5a1343d0e48b64eb32af8c00e8c6eb29359/corpus/GRETIL/corpus/sa_bAdarAyaNa-brahmasUtra.json

Licence: none stated for `corpus/` (no licence file in the repository; the
one statement, `dcs/data/readme.md`, "The data of the DCS and any data in
child directories are licensed under the Creative Common BY 4.0 (CC BY 4.0)
license.", covers `dcs/data` only). The layer is classed as the GRETIL texts
it annotates: nc.

## Delivery grains upstream serves (in the fetched cone)

| Grain | Path | Taken? |
|---|---|---|
| lemma file `{text, author, dataEntry, edition, lines: [[{w, v}]]}` | `corpus/GRETIL/corpus/sa_bAdarAyaNa-brahmasUtra.json`, `…/sa_antarvyAptisamarthana.json` | yes — one lemma line per text line, laid on the held passage the line lies in |
| reformatted text (`#` header, `||` meta lines, one Sanskrit line per line) | `corpus/GRETIL/sa_bAdarAyaNa-brahmasUtra.txt`, `…/sa_antarvyAptisamarthana.txt` | read for the join only; never loaded as text (the held gretil TEI is the library's text) |
| lemma file whose stem names no held gretil document (a mūla Hellwig split out of a held commentary: 8 of 254 upstream) | `corpus/GRETIL/corpus/sa_maitreyavyAkaraNa-C.json` (+ its `.txt`) | skipped by rule (unheld), counted |
| text lines with no lemma line (35 of 254 files; here the two closing colophon lines) | `sa_antarvyAptisamarthana.txt` (187 content lines, 185 lemma lines) | left unpaired, counted |
| provenance prose | `corpus/readme.md`, `corpus/GRETIL/readme.md` | read as provenance |

Outside the cone and never fetched: `corpus/VPC/` (the Vedic Prose Corpus,
a separate question), `dcs/`, `papers/`, `texts/`, `translations/`.

## The held side

`held/sa_antarvyAptisamarthana.xml` is the GRETIL TEI the library holds for
that work (mmehner/gretil-corpus-tei at `bf1ec8ec`, whole), so the join is
tested against real held text. The Brahmasūtra's held TEI is the gretil
fixture `test/fixtures/gretil/sa_bAdarAyaNa-brahmasUtra.xml` (whole).

Recipe (any further sample): take the `.txt` and `.json` of one stem from the
pinned commit whole, and the held TEI of the same stem from
`canonical/gretil/`.
