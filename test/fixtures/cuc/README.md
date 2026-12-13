# CUC fixture — Copenhagen Ugaritic Corpus (CACCHT/DT-UCPH)

Byte-verbatim trimmed slices of the pinned `tf/0.4.0` Text-Fabric dataset
of [github.com/DT-UCPH/cuc](https://github.com/DT-UCPH/cuc).

- **Retrieved:** 2026-12-13, from commit
  `039e5370eb297c06d34e0e9d67d0e954f8a36a69` (main), via raw GETs of
  `https://raw.githubusercontent.com/DT-UCPH/cuc/<commit>/tf/0.4.0/<name>.tf`
  (46 files, ≈ 5.4 MB; the dataset was written 2026-11-24).
- **Layout:** `tf/0.4.0/*.tf` mirrors the sparse workdir the adapter
  fetches; the license-bearing `README.md` (also in the sparse cone) is
  quoted below rather than checked in. `census/` holds the WHOLE
  `tablet.tf` of `tf/0.2.8` (the previous pin, 279 tablets) and of
  `tf/0.4.0` (456 tablets): the urn-stability census the adapter test
  reads. The tf/0.2.8 slice that backed the earlier adapter is retired —
  no test needs that shape any more.
- **Trim recipe:** headers byte-verbatim; data lines kept byte-verbatim for
  the twelve tablets below — their slot ranges plus every non-slot node
  (word, line, column, tablet, boundary, alias) whose first slot lies in
  them — with an explicit `node<TAB>` anchor where a dropped region
  precedes; empty-value lines drop (the family loads them as absent
  either way). `otype.tf` and `otext.tf` ride WHOLE — the census of
  record. The slices parse to exactly what the full dataset parses to for
  these tablets (checked against a dry parse of the full release).

## Delivery grains

Upstream serves one Text-Fabric dataset per release directory (`tf/0.1`
… `tf/0.4.0`; the adapter takes ONLY the pinned `tf/0.4.0`), plus a
README, release notes (`docs/`) and images — none parsed. Inside the
dataset, otype types seven node grains:

| grain | count | adapter |
|---|---|---|
| tablet | 456 | the DOCUMENT; 455 yielded — KTU 1.150 has no line at this release (one synthetic slot) and is skipped by rule, counted in `discovery_skips` |
| column | 534 | the citation's first part |
| line | 9,554 | the PASSAGE (164 whitespace-only lines skipped, listed in `empty_lines`) → 9,390 passages |
| word | 33,012 | tokens (32,848 on kept lines) |
| sign | 177,132 | the per-sign token lanes |
| boundary | 1,417 | rulings and breaks between lines → passage annotations (or document metadata when they touch no line) |
| alias | 3 | superseded KTU numbers (KTU 1.8, 1.99, 2.19) whose text lives inside another tablet → `catalogue_aliases` on that tablet, never documents |

Upstream's README advertises "456 texts" (366 KTU + 90 RIH II) — exact
against otype.

## Census of the full release (2026-12-13)

- tablet names: 441 `KTU <n>.<n>`, 15 `RIH <yy>/<nn><L>` (with the
  edition's brackets in three: `RIH 84/14[A]`, `RIH 84/[30B]`,
  `RIH 86/[03]`); all unique. Every one of the 279 tf/0.2.8 names is
  present byte-identical — none renamed.
- `language.tf` (WORD grain): Ugaritic 31,941 / Hurrian 681 / Akkadian
  130; absent on 260 words. No line mixes two languages.
  `tablet_language.tf`: Ugaritic 432, Hurrian 14, "Hurrian and Ugaritic"
  4, Akkadian 2, "Akkadian and Ugaritic" 1, absent 3 (KTU 5.24, 5.27,
  7.191).
- text: `{sign}{after}`; `after` = `.` ×15,987 (the word divider, also
  `uafter` 𐎟) and `₂` ×3. No NBSP sign remains (tf/0.2.8 had 5,325).
- `surface` (line grain): obv. 6,733 / rev. 2,418 / low.e. 241 / face 81
  / up.e. 55 / le.e. 23 / r.e. 2 / edge 1; `surface_cert` False 97.
- `column`: I 454 … VIII 1, `fragm. a` 1, `fragm. b` 2, `fragm. c` 1.
  `line_label` equals the integer line on every line.
- `emen`: restored 63,879 / excised 447 / missing 142 / redundant 85 /
  remark 70. `cert`: True 64,019 / False 26,433. `type` (sign): cons,
  sep, gap, unreadable, empty, editorial, divider, number, logogram,
  logogram_sep; (word): lexical, unreadable, gap, editorial, numeric,
  logogram, divider.
- tablet catalogue: `rih` on 90 (73 named KTU 9.x, 2 KTU 8.x, 15 by RIH
  number), `source_edition` "RIH II" on the same 90; `tablet_info` 2
  notes (KTU 1.7, KTU 1.84). No date or genre feature exists.

## The twelve tablet slices

| tablet | why |
|---|---|
| KTU 1.24 | held since tf/0.2.8; the divider pin (`ašr . nkl w ib .`) and the token/sign-lane pin; a ruling after line 39 |
| KTU 1.54 | held since tf/0.2.8 and now Hurrian (every word) — the language revision; one whitespace-only line |
| KTU 1.73 | "Akkadian and Ugaritic": lines 1–7 Akkadian, 8–18 Ugaritic — language at line grain |
| KTU 1.111 | "Hurrian and Ugaritic" with lines 1–13 unassigned → `und`; 15 boundaries |
| KTU 1.150 | the lineless tablet — the skip-by-rule specimen |
| KTU 1.152 | the `fragm. b` column (urn `fragm.b`) |
| KTU 1.21 | boundaries touching no line → document metadata |
| KTU 2.54 | two whitespace-only lines (I.7, I.8) |
| KTU 3.12 | holds the text of the superseded KTU 2.19 (alias node) |
| KTU 9.452 | a Ras Ibn Hani text named by its KTU number (`rih` RIH 80/04); `numbering` relative, `surface_source` "Recto", a break before line 1 |
| RIH 83/20C | the RIH-named shape (the name the tf/0.2.8 adapter refused) |
| RIH 84/14[A] | the edition's brackets inside a RIH name |

## License (verbatim, re-read 2026-12-13)

Every `.tf` header carries the machine-readable pair — upstream's British
spelling of the key:

> @licence=Creative Commons Attribution-NonCommercial 4.0 International License
> @licenceUrl=http://creativecommons.org/licenses/by-nc/4.0/

and the repo README carries the CC BY-NC 4.0 badge and Zenodo DOI
`10.5281/zenodo.10695308` → source class `nc`.
