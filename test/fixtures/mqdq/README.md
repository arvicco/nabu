# mqdq fixtures

Retrieved 2026-11-30 from the CLARIN-IT repository of ILC-CNR: the Musisque
Deoque deposit (hdl:20.500.11752/OPEN-555, "Musisque Deoque (MQDQ)",
Università Ca' Foscari Venezia; accessioned 2021-04-29). The deposit serves
ONE bitstream, `MQDQ.zip`:

    https://dspace-clarin-it.ilc.cnr.it/server/api/core/bitstreams/8c22928e-ad3d-429f-873a-780a72a90181/content

(17,784,940 bytes; the repository's md5 `1c30b8203f6838120031b8f064991140`,
matched; sha256
`bf5cd317e3d465257cb09ced24388c7cb2024163dba3fa2e7490cb8d333d6876`, the
adapter's pin). No login. The zip has no single top directory: its root holds
the 276 author directories, which map onto the workdir — this fixture tree
has the same shape.

Licence: the deposit's dc.rights, verbatim: "Creative Commons -
Attribution-ShareAlike 4.0 International (CC BY-SA 4.0)" (dc.rights.uri
http://creativecommons.org/licenses/by-sa/4.0/); every file's header:
`<licence target="http://creativecommons.org/licenses/by-sa/4.0">`
"Distributed under a Creative Commons Attribution-ShareAlike 4.0 Unported
License".

## Upstream's delivery grains (the whole pinned zip, 886 files)

| grain | count | adapter |
|---|---|---|
| `<AUTHOR>/<AUTHOR>-<work>.xml` — one TEI P5 text file per work (or per book: `HOR-car1` … `HOR-car4`) | 642 | TAKEN — one document each |
| `<AUTHOR>/<AUTHOR>-<work>-app.xml` — the critical apparatus of the text file beside it (every one has its text file) | 244 | REJECTED by rule — a word-id-anchored layer (lemma, readings, witness sigla resolved through per-section lists, loci similes, the ancient "contextus"), not text |

The zip holds no other file (directory entries only). Within a text file the
passages are the body's `<l>` (verse) and `<p>` (upstream's extra-text line:
a book or poem title, a rubric) elements; `<head>` carries the div labels the
citation reads, `<lb/>` is layout.

## Files (all WHOLE zip members, byte-identical to the pinned zip)

- `ABLAB/ABLAB-epig.xml` — Ablabius' epigram (2 verses), every word a `<w>`;
  era code 5 ("saec. III - IV me."); the div's met="F" (Phalecian) is the
  verses' metre.
- `ABLAB/ABLAB-epig-app.xml` — rejected-grain specimen: the apparatus of
  the file above (the contextus from Sidonius, witness/bibliography lists).
- `ARGVM_PL/ARGVM_PL-stic.xml` — the verse argument of Plautus' Stichus:
  two `<div2 type="carmen">` (abbr 1, 2) inside one unlabelled div1, each
  opening with an extra-text `<p n="">` (cited by position, @1); libxml
  ID errors ("001c001 is not an NCName"); era code 4.
- `CARM_ARV/CARM_ARV-carm.xml` — the Carmen Arvale: era code 1
  ("peruetusta"), undated; no author name; plain-text verses (no `<w>`)
  with an editorial supplement `&lt;pe tri&gt;`.
- `COM_INC/COM_INC-atel.xml` — Atellan fragments: verse 4 is wholly Greek
  (grc), written with Greek Extended oxia accents (U+1F77, U+1F71) that NFC
  folds to tonos — the adapter-boundary NFC case; lettered verses a–c.
- `MIMOGR/MIMOGR-ince.xml` — the anonymous mime fragments: the verse number
  "i" occurs twice (Choragium, Choraula) → the second cites as `i~2`;
  part="F"/"M" partial verses.
- `VAL_SORA/VAL_SORA-frag.xml` — Valerius Soranus: three fragment div1s
  labelled 1, 2, 7, each opening with an extra-text `<p n="0|1">`
  ("Epoptides", the work's title) → `1.0+1`.

## Reconciliation (whole-tree dry parse, 2026-11-30)

886 files = 642 text + 244 apparatus. 642 documents / 346,887 passages
(343,739 verses + 3,148 extra-text lines; 10 empty elements — 7 `<l>`, 3
`<p>` — carry no text and mint nothing), 0 parse errors; 244 skipped by rule,
0 unrecognized. 636 documents dated by the era code, 6 undated (codes 1 and
8); 29 carry xml_errors (ID-validity only); 101 passages wholly Greek.
