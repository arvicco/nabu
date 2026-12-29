# nabu-data fixtures (P51-W6 — the two-way loop closes)

Real published samples for **Nabu::FormLemma**, **Nabu::TibetanWords**,
**Nabu::VerbLemma** and **Nabu::Adapters::NabuData** — the datasets Nabu
itself PUBLISHES to
<https://github.com/arvicco/nabu-data> (built by `nabu data build`,
docs/nabu-data.md), registered back as a feature module (kind: module)
and consumed like any upstream. Kept rows are **byte-verbatim** published
lines; only the row SET was trimmed. Layout mirrors the post-fetch
canonical tree (`san/form-lemma/`, `xct/verb-lemma/` as in the repo).

## san/form-lemma (Nabu::FormLemma, P51-W6)

- **Retrieved:** 2026-07-29, from the owner's live checkout of the
  published repo (`~/Dev/nabu-data`, clean at commit `c50ef93` = the
  repo's `main`, "First datasets: san/form-lemma, xct/wylie-fold,
  xct/verb-lemma"; dataset v1.0.0 per its datapackage.json).
  - `san/form-lemma/form-lemma.csv` — full published file 428,825 rows,
    sha256 `c4c38ca718c3a78d2b4dfff84b57f070dd76888e5070761c1a3a5f31e1428ec0`.
  - `san/form-lemma/datapackage.json` — the dataset descriptor, WHOLE
    (verbatim copy; carries the upstream attribution chain: Hellwig's
    Digital Corpus of Sanskrit, CC BY 4.0, at DCS commit `04e0778`).
- **License:** CC BY 4.0 (the repo LICENSE is the CC BY 4.0 legalcode;
  per-dataset upstream chains ride each datapackage.json).
- The `lemmas.csv` sidecar and the `xct/wylie-fold` dataset are NOT
  sampled: each seam reads only its own file (Nabu::FormLemma →
  `form-lemma.csv`, Nabu::TibetanWords → `xct/segmentation/segmentation.csv`,
  Nabu::VerbLemma → `xct/verb-lemma/verb-lemma.csv`; wylie-fold has no
  consumer here yet).

### What was kept (269 of 428,825 rows + header)

Line numbers refer to the published file at commit `c50ef93`:

- **Line 2198** — `tapas,96401` with an EMPTY Form and `_` Unsandhied:
  one of the 2,988 lemma-only rows that index nothing (pinned honestly
  unreachable by form lookup).
- **Line 4483** — the `kﾱp` mis-encoding quirk (DCS carries U+FFB1 where
  kḷp is meant): pins the fold's slow path on real bytes.
- **Lines 77828–77855** — the bodhisattva block: the nominative
  `bodhisattvaḥ` the P48-r1 stem rule ALSO reaches, Unsandhied≠Form
  sandhi rows (`bodhisattvair` → `bodhisattvaiḥ`, `bodhisattvo` →
  `bodhisattvaḥ`), and the `bodhisatva` single-t spellings.
- **Lines 317208–317446** — the contiguous tapa/tapana/tapas
  neighborhood: the multi-lemma form `tapa` (→ tap VERB / tapa NOUN /
  tapas NOUN), the full tapas paradigm including the instrumental
  `tapasā` → `tapas` the stem rule CANNOT generate (the D48-a tier-2
  case), and many Unsandhied≠Form rows (`tapo` → `tapaḥ`, `tapaś` →
  `tapaḥ`).

## xct/segmentation (Nabu::TibetanWords, P54-1)

- **Retrieved:** 2026-07-30, from the owner's live checkout of the
  published repo (`~/Dev/nabu-data`, clean at commit `4640f73` =
  the repo's `main`, "Eleventh dataset: sux/value-signs — the Oracc
  Sign List, flattened").
  - `xct/segmentation/segmentation.csv` — full published file 319,162
    rows, sha256
    `29a17627200cbd58c1277bed75e3738fca9118409bdbc14f2b2a11ebb66c50cc`.
- **Kept:** the header plus the FIRST 300 rows, byte-verbatim — the
  gold segmentation of `urn:nabu:soas-tibetan:buston` passages 1–4
  (Tier=gold throughout, 179 distinct Form spellings). The opening rows
  are the seam test's expectations: rows 1–4 (`བདེ་བ`, `ར་`, `གཤེགས་པ`,
  `འི་` at offsets 0/5/7/14) are exactly the split Nabu::TibetanWords
  must reproduce from the slice's own token counts, clitic splits
  included.
- Refresh: from a clean checkout at the recorded commit,
  `head -301 xct/segmentation/segmentation.csv`. A new dataset release
  changes the full-file sha and MAY reorder rows — re-derive by content
  (the buston opening) and update the commit, sha and counts here and
  in `test/tibetan_words_test.rb`.

## xct/verb-lemma (Nabu::VerbLemma, P54-3)

- **Retrieved:** 2026-07-30, from the owner's live checkout of the
  published repo (`~/Dev/nabu-data`, clean at commit `4640f73` =
  the repo's `main`, "Eleventh dataset: sux/value-signs — the Oracc
  Sign List, flattened"; dataset v1.0.0 per its datapackage.json).
  - `xct/verb-lemma/verb-lemma.csv` — full published file 3,889 rows,
    sha256 `660a3bff950f333f8b14f624b51de30eaea76d6d21d9d07ccd4a22aad3c29533`.
  - `xct/verb-lemma/datapackage.json` — the dataset descriptor, WHOLE
    (verbatim copy; upstream chain: the Tibetan Verbs Database,
    tibetan-nlp TVD, CC0-1.0, at TVD commit `ca6ba75`).
- The `languages.csv`/`sources.bib` sidecars are NOT sampled:
  Nabu::VerbLemma reads only `verb-lemma.csv`.

### What was kept (72 of 3,889 rows + header)

Line numbers refer to the published file at commit `4640f73`:

- **Lines 2–61** — the head ཀ-block: the multi-source lemmas ཀེར
  (GT/TDC/PH, deliberately uncollapsed analyses) and ཀླུབ (a GT row
  disagreeing with the TDC/PH/GT/KN quartet), three ༼ད༽
  optional-suffix cells (lines 2, 43, 48 — `ཀེར༼ད༽`,
  `དཀྲོལ༼ད༽`, `བཀན༼ད༽`), and the ablauting ཀོང paradigm
  (Past `བཀོངས`) whose past stem ALSO belongs to the བཀོང KN row
  (line 60) — one form, two lemmas.
- **Lines 196–199** — the སྐྱེལ block: the TWO-group cell
  `སྐྱོལ༼ད༽༼སྐྱོལ༽` (optional suffix + alternate form) beside
  three plain-cell analyses of the same lemma.
- **Lines 805–808** — the འགྲོ suppletive paradigm: Past
  `ཕྱིན༼ད༽༼ཕྱིན༽` / Imperative `སོང` — the stems only the table
  can route back to the lemma.
- **Lines 1234–1237** — the འཆོར block: the BRACKETED Lemma spelling
  `འཆོར༼ཤོར༽` and the NESTED group `འཆོར༼ད༽༼ཤོར༼ད༽༽`
  (alternate form carrying its own optional suffix).

## License

CC BY 4.0 (the repo LICENSE is the CC BY 4.0 legalcode; per-dataset
upstream chains ride each datapackage.json).

## Refresh recipe

From a clean checkout of the published repo at the recorded commits,
keep the header plus the line ranges above, byte-verbatim (LF endings
upstream, preserved); copy each `datapackage.json` whole. A new dataset
release changes the full-file sha and MAY renumber lines — re-derive the
ranges by content (the tapas/bodhisattva blocks; the ཀེར/སྐྱེལ/
འགྲོ/འཆོར blocks) and update the commit, sha and counts here and in
the tests.

## grc, non and sga form-lemma (Nabu::Query::PublishedFormLemma)

- **Retrieved:** 2026-12-28, from the box's `canonical/nabu-data` checkout
  of the published repo (the datasets as released 2026-10-17). Kept rows
  are byte-verbatim published lines; only the row set was trimmed:
  - `grc/form-lemma/form-lemma.csv` — 671,940 rows in full, sha256
    `6c7804a696261cf20fc393367729c60a33999ed4ee1b468f0a53ecd2890036ed`;
    kept: the header and the rows of γάρ, δέ, εἰμί, καί, λόγος, λόγου,
    οὐ, τοῦ under ὁ, ἐν, ἔλεγε and ὁ (line numbers in manifest.yml).
  - `non/form-lemma/form-lemma.csv` — 310,842 rows, sha256
    `5798ead929d082676772496c250f127f1c817aff7436ef25d135d03502071b2b`;
    kept: four diplomatic spellings of konungr and one of ok.
  - `sga/form-lemma/form-lemma.csv` — 13,007 rows, sha256
    `1592ca515468c70ca9c23345e71865f8fb61f4a0baaf8bf3ed63cde9a435f0aa`;
    kept: three CorPH rows of the copula is.
- **Recipe:** `sed -n '1p;<lines>p' <canonical file>` with the line numbers
  the manifest's trim notes name.
- **Licence:** grc and non CC BY-SA 4.0 (GLAUx, Menota share-alike), sga
  CC BY 4.0 (the two St Gall editions are MIT) — each datapackage.json and
  LICENSE in the published repo carry the chain.
- The Hebrew table (`hbo/form-lemma`) is not sampled: its Lemma column is
  the Strong's number, not a citation form, and no reader uses it.
