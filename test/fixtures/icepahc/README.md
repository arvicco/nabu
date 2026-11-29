# IcePaHC fixtures — the Icelandic Parsed Historical Corpus, release 2024.03

Retrieved 2026-11-29 from
https://github.com/antonkarl/icecorpus/raw/master/release/icepahc-v2024.03.zip
(13,025,504 bytes, sha256
`fa58fc815767d5b6bb35062df38bd0118c65d07bd21fe3a3f6404933e7e7b454`; the
CLARIN-IS deposit hdl 20.500.12537/325 serves the same release). Licence:
CC BY 4.0 or any later version (the release `README`, copied here
verbatim, with the shipped `cc-by-4.0.txt`).

## Upstream's delivery grains

The zip holds one top directory, `icepahc-v2024.03/`, with four parallel
sets of 61 files each, named `<year>.<text id>.<genre code>.<ext>`:

| grain | what it is | the adapter |
|---|---|---|
| `psd/*.psd` | the parsed text: Penn bracketing behind a `/* … */` header comment, fused form-lemma leaves, case-suffixed tags | **taken — one document per file, one passage per tree** |
| `info/*.info` | the per-text record (Author, Birthdate, TextId, Textname, Edition, Date, Genre, Wordcount, Sample, Note/Notes) | mined onto its psd's document |
| `tagged/*.tagged` | the same leaves as form / tag / lemma columns | **rejected** — a derived view; skipped by rule |
| `txt/*.txt` | the raw text, one sentence per line | **rejected** — a derived view; skipped by rule |
| `README`, `cc-by-4.0.txt` | release notes and licence | read for the manifest; not a grain |

Reconciliation against upstream (dry parse of the whole zip): 61 psd →
61 documents, 61 info records all paired, 122 skipped by rule, 0
unrecognized — upstream's own 61 texts.

## The trimmed texts

Each psd fixture keeps the file's header comment byte-for-byte, then the
listed top-level tree blocks byte-for-byte (block ordinals 0-based in the
upstream file), in file order. The info files are whole and unchanged.

| fixture | blocks kept | why |
|---|---|---|
| `psd/1150.firstgrammar.sci-lin.psd` | 0–4, 70, 89 | Old Icelandic (isl:old); `(LB \|-\|)` verse-line breaks in the quoted poetry (blocks 70, 89) |
| `psd/1350.finnbogi.nar-sag.psd` | 0–3, 459 | the 1350 old/mid seam; page-and-ordinal IDs (`,625.1`); `Drauma<dash/>Finni` entity markup (block 459); its info file opens with a BOM |
| `psd/1480.jarlmann.nar-sag.psd` | 0–3, 182 | Middle Icelandic (isl:mid); a bare `(, <dash/>)` punctuation leaf (block 182); its info file is CRLF |
| `psd/2008.mamma.nar-fic.psd` | 0–3, 1743–1746 | Modern Icelandic (isl:mod); `bíl$ $inn` split words; block 1745 is one of the release's 17 ID-less trees, `( (VAG sofandi.-sofa))` |

## The rejected-grain specimens

- `tagged/1150.firstgrammar.sci-lin.tagged` — the first two sentence
  blocks of the upstream file, unchanged.
- `txt/1150.firstgrammar.sci-lin.txt` — the first two lines of the
  upstream file, unchanged.

Both must be counted in `discovery_skips` (skipped by rule, with a note),
never parsed.

## Re-cutting

Download the zip above, check its sha256, unzip, and copy the header plus
the listed blocks of each psd (top-level balanced parenthesis groups, each
with the whitespace that follows it), the four info files whole, the
README and licence whole, and the two specimens as described.
