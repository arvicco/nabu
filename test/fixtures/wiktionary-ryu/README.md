# wiktionary-ryu fixture

Trimmed REAL excerpt of kaikki.org's raw wiktextract extraction of English
Wiktionary, https://kaikki.org/dictionary/raw-wiktextract-data.jsonl.gz
(3,082,476,978 bytes gzipped; Last-Modified 2026-10-30, the enwiktionary
dump of 2026-10-01), cut 2026-12-26 from a held copy of that file. The
Okinawan index, https://kaikki.org/dictionary/Okinawan/, advertises "956
distinct words" (its own per-language JSONL is marked deprecated upstream);
the same extraction carries 1,203 records whose top-level `lang_code` is
`ryu` — 956 distinct words, one record per part of speech, 213 of them
kanji character records.

## Delivery grains

The raw extraction is one JSONL of every language, one wiktextract record
per line (a word × part of speech × etymology section). The wiktextract
module splits it by `lang_code`; this shelf reads the `ryu` split as its
ONE document (a dictionary shelf) and each record as an entry. Records of
other languages are not this shelf's grain (they route to their own
shelves or nowhere); there is no rejected grain inside the split.

## Cut

2 complete JSONL lines, byte-verbatim in dump order: lines 4 and 468 of the
`ryu` split — the records whose `word` is 馬 · 沖縄, chosen by rule:
the first record under 6,000 bytes with a gloss and an inherited, derived
or borrowed etymon, and the first other record under 15,000 bytes with a
worded descendant.

## Refresh

Re-split the held dump (`Wiktextract::Split` with code `ryu`, or any
top-level `lang_code` filter) and take the lines named above; the line
numbers hold for the 2026-10-30 extraction only.
