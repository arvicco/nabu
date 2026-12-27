# wiktionary-xmr fixture

Trimmed REAL excerpt of kaikki.org's raw wiktextract extraction of English
Wiktionary, https://kaikki.org/dictionary/raw-wiktextract-data.jsonl.gz
(3,082,476,978 bytes gzipped; Last-Modified 2026-10-30, the enwiktionary
dump of 2026-10-01), cut 2026-12-26 from a held copy of that file. kaikki.org serves no per-language page for Meroitic (https://kaikki.org/dictionary/Meroitic/ answers 404 on 2026-12-26:
below the listing threshold); the same extraction carries 53 records
whose top-level `lang_code` is `xmr`.

## Delivery grains

The raw extraction is one JSONL of every language, one wiktextract record
per line (a word × part of speech × etymology section). The wiktextract
module splits it by `lang_code`; this shelf reads the `xmr` split as its
ONE document (a dictionary shelf) and each record as an entry. Records of
other languages are not this shelf's grain (they route to their own
shelves or nowhere); there is no rejected grain inside the split.

## Cut

3 complete JSONL lines, byte-verbatim in dump order: lines 3, 25 and 39 of
the `xmr` split — the records whose `word` is bk · 𐦨𐦡𐦷𐦡𐦥𐦢 · 𐦳𐦣𐦫𐦡. bk and
𐦨𐦡𐦷𐦡𐦥𐦢 are chosen by rule:
the first record under 6,000 bytes with a gloss and an inherited, derived
or borrowed etymon, and the first other record under 15,000 bytes with a
worded descendant (a missing role falls back to the next glossed record
under 6,000 bytes). 𐦳𐦣𐦫𐦡 (line 39) is added for its two headword
romanizations (`forms` items tagged exactly `romanization`: qore, qurə) —
the keys a reader in Latin letters looks the Meroitic headword up by.

## Refresh

Re-split the held dump (`Wiktextract::Split` with code `xmr`, or any
top-level `lang_code` filter) and take the lines named above; the line
numbers hold for the 2026-10-30 extraction only.
