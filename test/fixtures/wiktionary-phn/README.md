# wiktionary-phn fixture

Trimmed REAL excerpt of kaikki.org's raw wiktextract extraction of English
Wiktionary, https://kaikki.org/dictionary/raw-wiktextract-data.jsonl.gz
(3,082,476,978 bytes gzipped; Last-Modified 2026-10-30, the enwiktionary
dump of 2026-10-01), cut 2026-12-24 from a held copy of that file. The
Phoenician index, https://kaikki.org/dictionary/Phoenician/, is not published (the language is below kaikki's listing threshold); the same extraction carries 193 records
whose top-level `lang_code` is `phn`.

## Delivery grains

The raw extraction is one JSONL of every language, one wiktextract record
per line (a word × part of speech × etymology section). The wiktextract
module splits it by `lang_code`; this shelf reads the `phn` split as its
ONE document (a dictionary shelf) and each record as an entry. Records of
other languages are not this shelf's grain (they route to their own
shelves or nowhere); there is no rejected grain inside the split.

## Cut

2 complete JSONL lines, byte-verbatim in dump order: lines 1 and 2 of the
`phn` split — the records whose `word` is 𐤀 · 𐤀𐤁, chosen by rule:
the first record under 6,000 bytes with a gloss and an inherited, derived
or borrowed etymon, and the first other record under 15,000 bytes with a
worded descendant (a missing role falls back to the next glossed record
under 6,000 bytes).

## Refresh

Re-split the held dump (`Wiktextract::Split` with code `phn`, or any
top-level `lang_code` filter) and take the lines named above; the line
numbers hold for the 2026-10-30 extraction only.

## The letter-descent cut

`descent-lines.jsonl` is a second cut, from the held split of the same
extraction (cut 2026-12-28): the character records of `𐤀` (line 1) and
`𐤏` (line 49), byte-verbatim — each with its structured Descendants tree
(Greek, then Coptic, Cyrillic, Gothic, Old Italic and Latin under it) and
an etymology whose earlier stages Unicode does not encode ("From
Proto-Canaanite , from Proto-Sinaitic , …"). The letter-descent tests
place it under the shelf's file name in a temporary canonical folder.
