# wiktionary-nci fixture

Trimmed REAL excerpt of kaikki.org's raw wiktextract extraction of English
Wiktionary, https://kaikki.org/dictionary/raw-wiktextract-data.jsonl
(26,613,558,507 bytes plain, 3,082,476,978 gzipped; Last-Modified
2026-10-30, the enwiktionary dump of 2026-10-01), read 2026-12-12 by HTTP
range requests — never the whole file. The Classical Nahuatl index,
https://kaikki.org/dictionary/Classical%20Nahuatl/, states "4,651 distinct words"; the same extraction's
per-language file (labelled DEPRECATED upstream) held 4,697 records.

## Delivery grains

The raw extraction is one JSONL of every language, one wiktextract record
per line (a word × part of speech × etymology section). The wiktextract
module splits it by `lang_code`; this shelf reads the `nci` split as its
ONE document (a dictionary shelf) and each record as an entry. Records of
other languages are not this shelf's grain (they route to their own
shelves or nowhere); there is no rejected grain inside the split.

## Cut

The 2 complete JSONL lines whose `word` is Portugal · chichi, byte-verbatim in
dump order, at byte offsets 64802433, 1959597625 of the plain JSONL — by rule, from
31 ranged windows (the first 100 MB, ten 25 MB windows every 2.6 GB,
twenty 25 MB windows every 1.3 GB from 1.95 GB): the first record under
6,000 bytes with a gloss and an inherited/derived/borrowed etymon, and the
first other record under 15,000 bytes with a worded descendant (a missing
role falls back to the next glossed record under 6,000 bytes).

## Refresh

Ranged GETs of the plain JSONL at the offsets above (each line ends at the
next newline); the offsets hold for the 2026-10-30 extraction only.
