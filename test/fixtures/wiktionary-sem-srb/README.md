# wiktionary-sem-srb fixture

Trimmed REAL excerpt of kaikki.org's raw wiktextract extraction of English
Wiktionary, https://kaikki.org/dictionary/raw-wiktextract-data.jsonl.gz
(3,082,476,978 bytes gzipped; Last-Modified 2026-10-30, the enwiktionary
dump of 2026-10-01), cut 2026-12-26 from a held copy of that file.
kaikki.org serves no per-language page for Old South Arabian
(https://kaikki.org/dictionary/Old%20South%20Arabian/ answers 404 on 2026-12-26: below
the listing threshold); the same extraction carries 127 records whose
top-level `lang_code` is `sem-srb`.

## Delivery grains

The raw extraction is one JSONL of every language, one wiktextract record
per line (a word × part of speech × etymology section). The wiktextract
module splits it by `lang_code`; this shelf reads the `sem-srb` split as its
ONE document (a dictionary shelf) and each record as an entry. Records of
other languages are not this shelf's grain (they route to their own
shelves or nowhere); there is no rejected grain inside the split.

## Cut

2 complete JSONL lines, byte-verbatim in dump order: lines 4 and 28 of the
`sem-srb` split — the records whose `word` is 𐩱𐩭𐩩 · 𐩪𐩷𐩧, chosen by rule:
the first record under 6,000 bytes with a gloss and an inherited, derived
or borrowed etymon, and the first other record under 15,000 bytes with a worded descendant.

## Refresh

Re-split the held dump (`Wiktextract::Split` with code `sem-srb`, or any
top-level `lang_code` filter) and take the lines named above; the line
numbers hold for the 2026-10-30 extraction only.
