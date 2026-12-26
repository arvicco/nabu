# wiktionary-xld fixture

Trimmed REAL excerpt of kaikki.org's raw wiktextract extraction of English
Wiktionary, https://kaikki.org/dictionary/raw-wiktextract-data.jsonl.gz
(3,082,476,978 bytes gzipped; Last-Modified 2026-10-30, the enwiktionary
dump of 2026-10-01), cut 2026-12-26 from a held copy of that file.
kaikki.org serves no per-language page for Lydian
(https://kaikki.org/dictionary/Lydian/ answers 404 on 2026-12-26: below
the listing threshold); the same extraction carries 51 records whose
top-level `lang_code` is `xld`.

## Delivery grains

The raw extraction is one JSONL of every language, one wiktextract record
per line (a word × part of speech × etymology section). The wiktextract
module splits it by `lang_code`; this shelf reads the `xld` split as its
ONE document (a dictionary shelf) and each record as an entry. Records of
other languages are not this shelf's grain (they route to their own
shelves or nowhere); there is no rejected grain inside the split.

## Cut

3 complete JSONL lines, byte-verbatim in dump order: lines 3, 38 and 42 of
the `xld` split — the records whose `word` is 𐤠𐤠𐤭𐤠 · 𐤡𐤦𐤭𐤠 · 𐤥𐤠𐤩𐤥𐤤𐤯𐤤𐤮.
𐤠𐤠𐤭𐤠 and 𐤥𐤠𐤩𐤥𐤤𐤯𐤤𐤮 are chosen by rule:
the first record under 6,000 bytes with a gloss and an inherited, derived
or borrowed etymon, and the first other record under 15,000 bytes with a worded descendant. 𐤡𐤦𐤭𐤠 'house, home' (line 38) is added because
Wiktionary romanizes it pira while its letters' Unicode names spell bira —
the two lookup keys a reader may type.

## Refresh

Re-split the held dump (`Wiktextract::Split` with code `xld`, or any
top-level `lang_code` filter) and take the lines named above; the line
numbers hold for the 2026-10-30 extraction only.
