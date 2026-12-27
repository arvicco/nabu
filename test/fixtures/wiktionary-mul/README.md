# wiktionary-mul fixture

Trimmed REAL excerpt of kaikki.org's raw wiktextract extraction of English
Wiktionary, https://kaikki.org/dictionary/raw-wiktextract-data.jsonl.gz
(3,082,476,978 bytes gzipped; Last-Modified 2026-10-30, the enwiktionary
dump of 2026-10-01), cut 2026-12-27 from the held copy of that file. The
Translingual index is https://kaikki.org/dictionary/Translingual/; the same
extraction carries 94,036 records whose top-level `lang_code` is `mul`.

## Delivery grains

The raw extraction is one JSONL of every language, one wiktextract record
per line (a word × part of speech × etymology section). The wiktextract
module splits it by `lang_code`; this shelf reads the `mul` split as its
ONE document (a dictionary shelf). Inside the split, upstream serves one
grain per part of speech:

- **character** (46,936 records) — ACCEPTED: the sign entries, each an
  entry of the shelf;
- **name** (27,526: taxonomic and other names) — REJECTED, skipped by
  rule; specimen: `A` (Austria), line 7 of the split;
- **symbol** (16,224: IPA letters, units, abbreviations, hazard marks) —
  REJECTED, skipped by rule; specimen: `X` (a hazard indicator), line 160;
- noun 1,353 · adj 1,113 · num 304 · punct 250 · prefix 136 · suffix 114
  · 80 others — REJECTED by the same rule (not sign entries); no specimen
  of their own, the rule is the part of speech alone.

Accepted 46,936 + skipped by rule 47,100 = 94,036, the split's own count.

## Cut

6 complete JSONL lines, byte-verbatim in dump order: lines 7, 23, 160,
22,497, 22,644 and 49,178 of the `mul` split — `A` (name), `国`
(character: the first Han character record under 2,500 bytes whose first
gloss is not a bare Kangxi-radical line), `X` (the first single-character
symbol under 1,500 bytes), and the character records of `ᚁ` (ogham
BEITH: a value, no etymology), `ᚠ` (runic FEHU: name, value and descent)
and `𐌅` (Old Italic VE: letter name and transliteration).

## Refresh

Re-split the held dump (`Wiktextract::Split` with code `mul`, or any
top-level `lang_code` filter) and take the lines named above; the line
numbers hold for the 2026-10-30 extraction only.
