# kalkar fixture

Trimmed REAL excerpt of stscoundrel's machine-readable edition of Otto
Kalkar, *Ordbog til det ældre danske Sprog (1300–1700)* (København,
1881–1918). Retrieved 2026-12-13 from
https://github.com/stscoundrel/old-danish-dictionary (default branch
main, commit 3f88d64; the data file last rebuilt 2024-06-02):

- `resources/dictionary.json.gz` — 6,589,011 bytes gzipped (17,618,449
  bytes of JSON), 45,245 records, sha256
  5bea6279d48db6cbdcb45f9a98db22243de775dfb47993eef15d445339062295
- `src/abbreviations.ts` — 56 lines, the book's abbreviation key

Provenance of the text: page images from the facsimile edition of
Historisk institutt, Universitetet i Bergen, with Statsarkivet i Bergen
(2000, www.hist.uib.no/kalkar); OCR (tesseract.js) and entry splitting
by Sampo Silvennoinen (github.com/stscoundrel/old-danish-dictionary-builder).
Raw OCR, uncorrected.

## Delivery grains

The repo is a Node.js package around ONE dataset:

- `resources/dictionary.json.gz` — a gzipped, pretty-printed JSON array
  of `{"headword", "definitions": [...]}` records, plain OCR text, no
  markup — **ACCEPTED** as the one dictionary document (each record an
  entry; records with no definition text skip by rule inside the parse).
- `src/abbreviations.ts` — the book's abbreviation key as package code
  (a TypeScript Map plus a lookup function) — **REJECTED** by rule (not
  entries; the bodies keep the abbreviations verbatim), skipped and
  counted in discovery_skips with its note. Pinned here whole.
- `src/` (the rest), tests, `.yarn/`, package files — the package code
  and tooling, not data.

Elsewhere, not fetched: the author's norse-dictionaries-sqlite repo
carries `old-danish-dictionary.json` (18,199,146 bytes, 45,408 records,
committed 2024-03-29) — an older build, before the fixes this repo's
2024-05/06 rebuilds carry.

Reconciliation: 45,245 records → 45,204 entries + 41 records skipped by
rule (no definition text); README: "contains over 45 000 entries" (no
exact upstream total) + 1 file skipped by rule.

## Cut

- `resources/dictionary.json.gz`: the 7 records at 0-based array
  positions 0, 3, 11, 416, 680, 37491, 42590, byte-verbatim objects in
  upstream order inside a re-closed array, re-gzipped — Abbot (a plain
  three-definition entry), the Abe homograph pair (noun and verb, the
  only two "Abe" records), Aftyste (OCR "<" debris opening the body),
  Aasen (no definition text: the skip-by-rule specimen), Ting (the probe
  word) and "Venderne." (an OCR-damaged headword, kept verbatim).
- `src/abbreviations.ts`: whole.

## Refresh

Re-fetch both files from the repo's main branch, gunzip, and re-select
the same positions (verify the headwords match: the array order is the
only identity upstream carries).
