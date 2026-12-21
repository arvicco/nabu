# pvl-collation fixtures

`pvl.xml` — 18 real `<block>` elements of David J. Birnbaum's interlinear
collation of the Primary Chronicle, byte-verbatim (each block exactly as
upstream writes it, indentation included), with the file's own XML
declaration, `xml-model` line, header comment and `<pvl>` root kept,
cut from:

https://raw.githubusercontent.com/djbpitt/pvl-collatex/9da3132d2a21040ea1530601395a9adb2ed4f8db/pvl.xml

Retrieved 2026-12-21 (commit 9da3132, 2017-12-11 — the repository's last
push). The full file: 9,630,034 bytes, 8,239 blocks.

License — the repository has no licence file; the project site
http://pvl.obdurodon.org/ (maintained by David J. Birnbaum) marks its
pages "Creative Commons BY-NC-SA 3.0 Unported License" (badge linked to
http://creativecommons.org/licenses/by-nc-sa/3.0/). These blocks are
redistributed under it, non-commercially. Credit: David J. Birnbaum,
pvl-collatex; the interlinear edition of Donald Ostrowski et al.

## Delivery grains (the repository at 9da3132)

- `pvl.xml` — the data; the one file the adapter fetches.
- `pvl.rnc` (its RELAX NG schema) and `pvl.xpr` (the editor's project
  file).
- `collatePvlPullParser.py`, `compare_exact-near.py`, `test.py` — the
  CollateX tooling.
- `output_exact.txt`, `output_near.txt`, `comparison.txt`,
  `comparison-analysis.xlsx`, `2017-11-30_comparison-analysis.txt` —
  outputs derived from pvl.xml.
- `README.md`.

Only pvl.xml is fetched (a commit-pinned single-file fetch), so no other
grain reaches canonical/. Inside pvl.xml: the block (the passage, cited
`<column>.<line>`) and the witness element (the document: 9 manuscripts
Lav Tro Rad Aka Ipa Xle Kom NAk Tol, 3 editions Bych Shakh Likh, and
Ostrowski's paradosis Ost). A witness element without text — `<omitted/>`,
`<end/>`, `<textEnd/>`, a `<blank/>`, an empty `<Bych/>` — is no passage.

## The cut (file order; block index in the full file → citation → why)

- 0–4 → 0.1, 0.2, 0.3, 0.4, 1.1 — the opening: the title line in every
  witness, `<pageRef>`, `<sup>`, `<lb/>` inside a word, `<problem>`,
  `<marginalia>` as the reading (Ipa 0.3), `<omitted/>` (Rad, Aka 0.4),
  and the Trinity copy present.
- 160 → 8.22 — Ostrowski's `<choice>` of two `<option>`s.
- 222 → 11.13/14 — a block spanning two lines (upstream's label kept).
- 440 → 20.12a — empty `<Bych/>`, `<Shakh/>`, `<Likh/>`; an alphabetic
  line suffix.
- 732 → 31.22 — `<textEnd/>`: the Trinity copy's last line.
- 1381 → 54.16 — the Novgorod First Chronicle's Kom and Tol begin.
- 1453 → 56.28 — NAk joins.
- 3644 → 131.11 — `<sub>`, `<pb/>`.
- 3663 → 132.1 — an empty `<Ost/>`.
- 4673 → 166.10 — an empty `<problem extent="4"/>` (a gap of four letters).
- 6780 → 241.1 — `<blank/>`; Bych and Likh print a row of dots with
  their page,line reference written as `<marginalia>232,15</marginalia>`
  (559 such in the file — the editions' references, not text).
- 8076 → 281.7 — the file's one `<note>`.
- 8195 → 286.6 — `<end/>` (the Academy copy has ended); the Laurentian
  and Radziwiłł copies' last line.
- 8238 → 286.7pp — the file's last block (Ipa and Xle only).

Re-cut: fetch the URL above and keep the blocks at the listed indices
(0-based, in file order) between the file's header and `</pvl>`.
