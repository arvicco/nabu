# MAM fixtures

Real upstream samples of Miqra according to the Masorah (MAM), the
Aleppo-based Masoretic edition of the Hebrew Bible prepared by Seth (Avi)
Kadish at Hebrew Wikisource, from the MAM-basics repository (CLAUDE.md
fixture rules).

- **Retrieved:** 2026-12-20, from a sparse clone of
  `https://github.com/bdenckla/MAM-basics` at HEAD
  `66e86d9862d502fc835884df1272d8223dd412a1`, cone `MAM-morphhb/` +
  `DATA-LICENSES.md` (the repository is ~550 MB; the cone ~8 MB).
- **License (verbatim, `MAM-morphhb/LICENSE.md`, copied here beside the
  slice):** "All of the material is available under the CC-BY-SA 4.0
  license … Attribution in English and all languages other than Hebrew
  shall be to 'Hebrew Wikisource' (or an equivalent translation) with a
  direct link to the following page: Miqra according to the Masorah
  (https://en.wikisource.org/wiki/User:Dovi/Miqra_according_to_the_Masorah#beginning)."
  `DATA-LICENSES.md` maps `MAM-morphhb/` to "MAM's CC-BY-SA 4.0"; the
  repository's GPL-3.0 `LICENSE` covers its code only → source
  `license_class: attribution`. CC BY-SA permits these fixtures in a public
  repository.

## Delivery grains upstream serves

MAM-basics carries MAM in several product trees (the older MAM-OSIS and
MAM-parsed repositories are redirect hosts since 2026-09):

| Grain | Taken? |
|---|---|
| `MAM-morphhb/MAPM.xml` — one OSIS file, the whole Bible, BHS numbering, qere marked, parashot and Psalms' books as sections, poetic lines | **taken**: one document per `<div type="book">` (39), one passage per verse |
| `MAM-OSIS/mapm.osis.xml` — the SWORD/STEPBible OSIS export (no parashot, no marked qere; "not kept continuously current") | not fetched — the same text in a poorer shape |
| `MAM-parsed/plus/*.json` — the full Wikisource parse (templates, documentation notes) | not fetched — the same text; its documentation apparatus is declared coarse |
| `MAM-simple/json-vtrad-{mam,bhs,sef}/` — simplified JSON in three versifications | not fetched — the same text |
| `MAM-for-Sefaria/` — CSV for Sefaria | not fetched — the same text |

The rejected grains live outside the sparse cone, so no specimen of them
reaches the fetched tree and nothing is skipped at discovery.

Upstream's own count (MAPM.xml's milestones, 2026-12-20): 39 books, 929
chapters, 23,211 verses. The WLC numbers 23,213: MAM's text has no
Joshua 21:36–37 (upstream's variant note at Josh 21:35).

## Files

`MAM-morphhb/MAPM.xml` is a **trim** of the 7.7 MB upstream file:
byte-verbatim upstream lines — the header, the whole chapters below, and
the `div`/`p`/`lg` container and title lines that enclose them — with the
containers of dropped chapters left out and the closing `</div>` lines of
the trim's still-open groups written at the end. 201 verses:

| Chapter | Why |
|---|---|
| Gen 1 | the first section (parashah בראשית, scope Gen.1.1–6.8), the big bet seg + its `x-slh-word` note, petuḥah breaks (two `<lb/>`), x-paseq |
| Exod 20 | the Decalogue: setumah breaks (one `<lb/>` + IDEOGRAPHIC SPACE opener), dual cantillation with CGJ (U+034F), two English `variant` notes on MAM's own numbering, mark order NFC would rewrite |
| Ps 23 | poetic lines (`<lg>`/`<l level>`), the verse crossing two or three lines; inside Psalms' first book section |
| Ruth 1, Ruth 3 | ketiv/qere pairs (1:8 …), qere velo ketiv `[…]` (3:5, 3:17), ketiv velo qere `(…)` (3:12) |
| Isa 66 | the good ending (`x-good-ending` seg) inside the book's last verse |
| Jer 10 | 10:11, the one Aramaic verse of Jeremiah |
| Dan 2 | the switch to Aramaic at 2:4 (2:1–3 Hebrew) |

`MAM-morphhb/LICENSE.md` is upstream's file, whole.
