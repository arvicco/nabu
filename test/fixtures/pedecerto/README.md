# pedecerto fixtures — Latin metrical scansions (P44-7)

Four files trimmed from the pedecerto bulk artifact
`https://www.pedecerto.eu/allpedecertoscans.zip` (12 MB, 469 XML files, one
per author-work), downloaded and unpacked **2026-07-24**. The zip carries
TWO top-level entries — `allpedecertoscans/` beside a macOS `__MACOSX/`
junk dir (verified 2026-07-25 in the landed first sync) — so ZipFetch's
single-top-dir strip does not fire; each file is `<AUTHOR>-<work>.xml`.

All files are **trimmed** (head kept verbatim, only the first few lines of
each division retained) — they are NOT independently refetchable (there is no
per-file URL; re-acquiring means downloading the whole zip and re-trimming),
so the manifest records them `refetchable: false` with the zip as `upstream`.

## Shape (what the parser reads)

```
<document>
  <head><author>…</author><title>…</title>
        <rights><licence>…by-nc-nd/4.0…</licence></rights></head>
  <body>
    <division title="1">                          # book number (absent in single-book works)
      <line name="1" meter="H" pattern="DSDS">    # line number · meter code · foot pattern
        <word sy="1A" wb="CM">Quid</word>         # per-word syllable positions + word-boundary type
        …
```

- `division/@title` is the book number (a clean integer for the held classical
  works); `line/@name` is the line number within it. The pedecerto citation is
  therefore `book.line` (`1.1`) when a division wraps the line, or bare `line`
  (`1`) for single-book works. This maps directly onto Perseus's CTS
  `book.line` passage citation.
- `line/@meter`: `H` hexameter (dominant: 227,791 of ~300k lines), `P`
  pentameter (elegiac couplet second verse), plus ~20 other verse codes.
- `line/@pattern`: the dactyl/spondee pattern of the line's resolvable feet
  (`D`/`S`), empty on some non-hexameter lines.

## The four fixtures

- `allpedecertoscans/VERG-geor.xml` — Vergil, *Georgica* (`VERG-geor`),
  hexameter, trimmed to book 1 lines 1–3 + book 2 lines 1–2. Exercises the
  `book.line` citation path and multi-division resolution. Crosswalks to the
  held Perseus work `phi0690.phi002` (Vergil textgroup, Georgics).
- `allpedecertoscans/OV-ibis.xml` — Ovid, *Ibis* (`OV-ibis`), an **elegiac**
  poem with NO `<division>`, trimmed to lines 1–3. Exercises the bare-`line`
  citation path and a mixed `H`/`P` meter run. Crosswalks to `phi0959.phi010`.
- `allpedecertoscans/PROP-ele1.xml` — Propertius, *elegiae 1* (`PROP-ele1`),
  trimmed 2026-07-25 (from the 2026-07-24 zip) to poem 1 lines 1–3 + poem 2
  lines 1–2. A **per-book** file: its `division/@title` numbers the POEMS of
  book 1 (the book lives in the FILENAME), while Perseus cites
  `book.poem.line` — exercises the P45-5 `[work, book-prefix]` crosswalk
  path (`["phi0620.phi001", "1"]`, so division 2 line 1 → Perseus `1.2.1`).
- `allpedecertoscans/AVSON-appe.xml` — Ausonius, *appendix Ausoniana*
  (`AVSON-appe`), trimmed 2026-07-25 (head verbatim + the first `<line>`).
  **MALFORMED upstream, offending bytes preserved**: raw `<emph>` markup
  inside `division/@title` (unescaped `<` in an attribute value) — 12 of the
  artifact's 469 files ship this way (the whole `AVSON-*` set +
  `SEN-epig.xml`, verified 2026-07-25 against the landed first sync). The
  P44-i3b fixture: the producer must census this file by name and carry on,
  never abort the batch.

## The offset elegy (a second workdir)

- `offset/allpedecertoscans/PROP-ele4.xml` — Propertius, *elegiae 4*,
  trimmed 2026-12-20 from the held copy of the same zip: head verbatim +
  division (poem) 2 lines 9–14 and 51–54. The held Perseus edition
  (`perseus-lat3`) keeps the traditional numbering across the line its
  editor deletes after 4.2.10 (it has no 4.2.11), while pedecerto numbers
  consecutively — so from line 11 on, pedecerto line N is Perseus 4.2.N+1,
  and a citation-only join put the hexameter "Vidi ego labentis…" on the
  pentameter "atque Sabina feri contudit arma Tati" (4.2.53). The fixture
  for the producer's text-checked join. It lives in its own workdir
  (`offset/`) so the four files above keep their own census.

License (per-file, verbatim in each `<rights>`): CC BY-NC-ND 4.0 — matches the
site license read for the packet → class `nc`, attribution + no-substantial-
alteration (satisfied by canonical-means-canonical).
