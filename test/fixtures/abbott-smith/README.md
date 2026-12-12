# abbott-smith fixture

Trimmed REAL excerpts of the TEI edition of G. Abbott-Smith, *A Manual
Greek Lexicon of the New Testament* (New York: Scribner's, 1922).
Retrieved 2026-12-13 from
https://github.com/translatable-exegetical-tools/Abbott-Smith (branch
master, head 8c00cb244761aa23659421a8cbbbf7a3b27b7d59). License: README
"The lexicon (abbott-smith.tei.xml), including the marked up version in
this repository, is in the public domain."

## Delivery grains

The repository serves one lexicon in several shapes:

- `abbott-smith.tei.xml` (5,698,817 B) — CrossWire TEI-with-OSIS, one
  `<entry n="headword|Strong's">` per article under
  `<body>/<div type="letter">` — **ACCEPTED**, the one dictionary
  document. Inside it, `<back>` carries Appendix A (the irregular verbs:
  257 `<entry>` rows with no `@n`, a lemma and its principal parts) —
  skipped by rule inside the parser and counted.
- `abbott-smith.tei_lemma.xml` (5,711,412 B) — the same entries with
  `@n` split into `@lemma`/`@strong` — **REJECTED** (a twin). Specimen
  pinned.
- `gnt2asLookups.js` (223,305 B) — a MorphGNT-lemma → headword lookup
  table, project tooling — **REJECTED**. Specimen pinned.
- `releases/v0.1` … `releases/v0.15` — superseded partial pre-1.0
  releases, each as `.xml` and `.zip` (12 files) — **REJECTED**. The
  v0.1 `.xml` specimen pinned.
- `releases/sword/` — the SWORD module's OSIS conversion of an early
  release (`abbott-smith.osis.xml`, `abbottsmithgenbook.zip`) —
  **REJECTED**. The `.xml` specimen pinned.
- `manualgreeklexic00abborich.pdf` (32,538,938 B) — the archive.org
  scan the markup was made from — **REJECTED**, counted when present,
  not pinned (a binary page scan cannot be trimmed meaningfully).
- `editor/`, `scripts/`, `module-making/`, the XSL/CSS under
  `releases/` — markup tooling, not data.

Reconciliation (dry parse of the full file, 2026-12-13): 6,153
`<entry>` elements = 5,896 body entries accepted + 257 Appendix A rows
skipped by rule; 17 files skipped by rule. Upstream advertises no final
entry total (its 2013 v0.5 changelog said 5,726, before completion).

## Cut

- `abbott-smith.tei.xml`: byte-verbatim line ranges of upstream — the
  header (lines 1–39, front matter dropped), `<body>` with letter Α
  (entries α|G1, ἀγαπάω|G25, ἀγάπη|G26), letter Γ (the
  γαμίζω/γαμίσκω `<superEntry>`), letter Ε (ἐνκαίνια, an entry with no
  Strong's number), then `<back>` with the Appendix A head and its first
  two rows; closing tags re-added.
- `abbott-smith.tei_lemma.xml`: header + the ἀγάπη entry, closing tags
  re-added.
- `gnt2asLookups.js`: its first 20 lines.
- `releases/v0.1/abbott-smith.v0.1.xml`: its first 36 lines + the
  α|G1 entry line.
- `releases/sword/abbott-smith.osis.xml`: its first 21 lines.

## Refresh

Re-fetch from master and re-cut the same entries by `@n`.
