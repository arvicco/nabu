# adl fixtures

Retrieved 2026-12-07.

- The text repository: https://github.com/kb-dk/public-adl-text-sources
  (default branch master, at commit 582a26483e41f861df5ef97158aead8e53603962,
  2026-08-25; about 95 MB), shallow-cloned; files below as served at
  `https://raw.githubusercontent.com/kb-dk/public-adl-text-sources/master/texts/<file>`.
- The copyright overview: https://tekster.kb.dk/pages/adl-overview-copyright
  ("Oversigt over ophavsret i Arkiv for Dansk Litteratur", "Sidst ændret:
  17-06-2025"), fetched with a plain GET. `#fetch` materializes this page
  verbatim as `adl-copyright.html` at the canonical root; this directory has
  the same shape (`adl-copyright.html` beside `texts/`).

Licence: per volume. The overview marks every volume FRI ("Fri af
ophavsret"), DSL ("Ophavsret: Det Danske Sprog- og Litteraturselskab") or
"SATS m.v." (typesetting protection and related rights, DSL). The Royal
Danish Library, by e-mail, 2026-12-03: the works marked FRI on the ADL
copyright list are free of copyright. Only FRI volumes load.

## Upstream's delivery grains

| grain | count | adapter |
|---|---|---|
| `texts/<volume>.xml` — one TEI file per printed volume, the works inside it as divs or nested `<text>`s with `@decls` | 498 | TAKEN when the overview marks the file FRI (268); DSL (166) and SATS m.v. (64) skipped by rule with the class in the note; a file the overview does not name skipped by rule as unmatched (none at retrieval) |
| — of which facsimile-only skeletons (page breaks only, no transcribed character; the `…tom.xml` stubs and 15 more) | 159 (107 FRI) | an FRI skeleton is declined at parse (`Nabu::DocumentSkipped`, "facsimile-only skeleton"), never quarantined |
| `texts/schemas.xml` — the editors' schema locating rules (not TEI) | 1 | skipped by rule |
| repository root: README.md and five more Markdown notes, the XSLT and shell extraction scripts, `tei_all.rng`/`.rnc`, `adl-volumes.csv` (a volume catalogue whose fields the TEI headers and the overview also carry) | 13 | documentation and tooling — never walked |
| the overview page's rows | 502 (FRI 269, DSL 166, SATS m.v. 67) | the class source; 4 rows name a file the repository lacks (ingemann03val FRI; gyllem13, kidde05val, oehl07val SATS) — harmless |

No TEI header carries the class: 32 files hold an `<availability>`, all
"© <year> by <publisher>" print notices, on 28 FRI and 4 SATS volumes.

## Files

- `adl-copyright.html` — TRIM of the overview: the head reduced to its
  title, navigation/scripts/styles/footer dropped; the table's header rows
  (the per-class counts and the column legend) whole, and 7 of the 502
  volume rows verbatim: the six fixture volumes and `ingemann03val.xml` (an
  FRI row whose file the repository does not hold).
- `texts/munp3.xml` — WHOLE. FRI. Gustaf Munch-Petersen, an unpublished
  poem of 1931: one work div, two heads, 48 verse lines, no `<pb>` (tails
  cite page `0`).
- `texts/wessel-lykken.xml` — TRIM. FRI. J. H. Wessel, *Lykken bedre end
  Forstanden* (comedy): the whole `<text>` is the work (`@decls` on the
  root text); front = title page only (furniture, mints nothing); the cast
  list (`list/head/item`, a `p` wrapping a stage direction); act 1 scene 1
  cut after four speeches (a `<pb>` inside the second); act 5 cut to the
  last seven speeches of scene 10 (an inline `<stage>` inside a speech, a
  `<pb>` between speeches) and the closing `p`. Edition date `[s.a.]`.
- `texts/fibiger02val.xml` — TRIM. FRI. Mathilde Fibiger, *"Et Besøg"*
  (1851, prose letters): the root text is the work, the body sits in
  `group/text`; the motto div (a `p` and four verse lines), the first
  letter's head, stage-typed salutation and two paragraphs (a `<pb>` inside
  the second), the third letter's head and paragraphs including the one
  holding an anchored `<note>` and a `<pb>`, and the signature.
- `texts/fibiger05tom.xml` — WHOLE. FRI. A facsimile-only skeleton
  (`<pb>`s and one empty `<p>`).
- `texts/tycho08tom.xml` — WHOLE. DSL — the rejected-class specimen.
- `texts/knud08tom.xml` — TRIM. SATS m.v. — the rejected-class specimen:
  the header with the first of its 23 work bibls, the front cut to its
  first page break, the body to its first work div.
- `texts/schemas.xml` — WHOLE. The rejected non-volume grain.

## Cut recipe

Whole files were written from the shallow clone and byte-compared with
`cmp` (identical). Trims keep whole lines only, in upstream order, closing
the elements the cut leaves open; every kept line was checked to occur
verbatim in its upstream file. One known deviation: line 81 of
`fibiger02val.xml` lacks the single trailing space upstream has before the
next `<pb>` (the cut dropped it); whitespace collapses in the parsed text,
so the passage is unchanged.

## Reconciliation (whole-tree dry parse, 2026-12-07)

The overview: 502 rows = FRI 269 + DSL 166 + SATS m.v. 67 (its own header
counts). The repository: 498 volume files, all on the overview; 4 overview
rows have no file. Discover: 268 FRI refs; skipped by rule 166 DSL + 64
SATS m.v. + 1 schemas.xml = 231; 0 unrecognized. Parse: 107 FRI skeletons
declined; 161 documents / 520,701 passages, 0 errors.
