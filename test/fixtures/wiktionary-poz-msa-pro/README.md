# wiktionary-poz-msa-pro fixture

Trimmed REAL excerpt of kaikki.org's raw wiktextract extraction of English
Wiktionary, https://kaikki.org/dictionary/raw-wiktextract-data.jsonl.gz
(3,082,476,978 bytes gzipped; Last-Modified 2026-10-30, the enwiktionary
dump of 2026-10-01), cut 2026-12-30 from a held copy of that file. kaikki.org
lists no per-language page for a language this small (https://kaikki.org/dictionary/Proto-Malayo-Sumbawan/ was not
requested); the same extraction carries 19 records whose
top-level `lang_code` is `poz-msa-pro`.

## Delivery grains

The raw extraction is one JSONL of every language, one wiktextract record
per line (a word × part of speech × etymology section). The wiktextract
module splits it by `lang_code`; this shelf reads the `poz-msa-pro` split as its
ONE document (a dictionary shelf) and each record as an entry. Records of
other languages are not this shelf's grain (they route to their own
shelves or nowhere); there is no rejected grain inside the split.

## Cut

2 complete JSONL lines, byte-verbatim in dump order: lines 1 and 2 of the
`poz-msa-pro` split — the records whose `word` is habu · wada, chosen by rule:
the first record under 6,000 bytes with a gloss and an inherited, derived or
borrowed etymon, and the first other record under 15,000 bytes with a worded
descendant (a missing role falls back to the next glossed record under 6,000
bytes). The split carries no typed etymon (0 etymon rows), so the first role
fell back to the first glossed record under 6,000 bytes.

## Refresh

Re-split the held dump (`Wiktextract::Split` with code `poz-msa-pro`, or any
top-level `lang_code` filter) and take the lines named above; the line
numbers hold for the 2026-10-30 extraction only.
