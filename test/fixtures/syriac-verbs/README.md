# syriac-verbs fixture

Trimmed REAL sample of Classical Syriac Verbal Paradigms (Helen
Sims-Williams and Shuan Osman Karim, 2026), the authors' repository
https://github.com/helensimsw/syriac-verbs, whose tree equals the Zenodo
v1.0 deposit (record 25500709, syriac_verbs.zip, 1,646,140 B, md5
5f46843c83ca098c4b8b6f4d89f21ecd, both read 2026-12-26). Cut 2026-12-26
from that zip. Licence: "The dataset is is licensed under CC BY-SA 4.0"
(README, verbatim).

## Delivery grains

- `paralex_data/forms.csv` — the paradigm: one row per lexeme × cell ×
  analysis level (abstract, morphological, phonological, phonetic form),
  overabundant cells in several rows. TAKEN (the entry's body reads the
  phonetic-form rows). Upstream: 125,228 rows.
- `paralex_data/lexemes.csv`, `roots.csv`, `cells.csv` — the lookup
  tables an entry reads (467 lexemes, 300 roots, 61 cells).
- `paralex_data/tags.csv` and the other metadata tables
  (features-values, sounds, graphemes, sources.bib, the data sheet, the
  Frictionless package) — read by no entry.
- `stems.csv`, `verbal_affixes.csv`, `nominal_affixes.csv` — the
  generator's inputs (stem templates and affixes, not forms of a lexeme):
  REJECTED by rule, counted in discovery_skips; `nominal_affixes.csv` is
  pinned here whole as the specimen.

## Cut

- `paralex_data/forms.csv` — the header and every row of the lexemes
  KTB_peal ("write", a sound root, with the overabundant 1st plural
  perfect) and BNA_peal ("build", a III-weak root), byte-verbatim in file
  order (536 rows).
- `paralex_data/lexemes.csv` — the header and those two rows.
- `paralex_data/roots.csv` — the header and the rows KTB and BNY.
- `paralex_data/cells.csv`, `paralex_data/tags.csv`, `nominal_affixes.csv`
  — whole.

## Refresh

Take the same rows from the repository's (or the deposit's) files.
