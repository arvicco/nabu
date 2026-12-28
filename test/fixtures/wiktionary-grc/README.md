# wiktionary-grc fixture

Trimmed REAL excerpt of kaikki.org's raw wiktextract extraction of English
Wiktionary, https://kaikki.org/dictionary/raw-wiktextract-data.jsonl
(26,613,558,507 bytes plain, 3,082,476,978 gzipped; Last-Modified
2026-10-30, the enwiktionary dump of 2026-10-01), read 2026-12-12 by HTTP
range requests — never the whole file. The Ancient Greek index,
https://kaikki.org/dictionary/Ancient%20Greek/, states "65,105 distinct words"; the same extraction's
per-language file (labelled DEPRECATED upstream) held 69,171 records.

## Delivery grains

The raw extraction is one JSONL of every language, one wiktextract record
per line (a word × part of speech × etymology section). The wiktextract
module splits it by `lang_code`; this shelf reads the `grc` split as its
ONE document (a dictionary shelf) and each record as an entry. Records of
other languages are not this shelf's grain (they route to their own
shelves or nowhere); there is no rejected grain inside the split.

## Cut

The 2 complete JSONL lines whose `word` is πάθος · μήν, byte-verbatim in
dump order, at byte offsets 2616597352, 3262245965 of the plain JSONL — by rule, from
31 ranged windows (the first 100 MB, ten 25 MB windows every 2.6 GB,
twenty 25 MB windows every 1.3 GB from 1.95 GB): the first record under
6,000 bytes with a gloss and an inherited/derived/borrowed etymon, and the
first other record under 15,000 bytes with a worded descendant (a missing
role falls back to the next glossed record under 6,000 bytes).

Added 2026-12-13, first in dump order: the `τρία` record (num), line 6 of
the `grc` split of the same extraction — the split's first form-of-only
record under 1,500 bytes (every sense a form_of pointer), pinning that
this shelf, without the family's form-of opt-in, mints form-of records as
entries.

## Refresh

Ranged GETs of the plain JSONL at the offsets above (each line ends at the
next newline); the offsets hold for the 2026-10-30 extraction only.

## The letter-descent cut

`descent-lines.jsonl` is a second cut, from the held split of the same
2026-10-30 extraction (cut 2026-12-28): the character records of `Ο`
(line 95: "From Phoenician 𐤏 (ʿ, “ʿēn”)"), `Ω` (line 98: "The most common
uppercase form is a variant of omicron (Ο) …") and `ω` (line 153: "From Ω
curved upward."), byte-verbatim. The letter-descent tests place it under
the shelf's file name in a temporary canonical folder.
