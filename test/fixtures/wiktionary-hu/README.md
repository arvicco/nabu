# wiktionary-hu fixture

Trimmed REAL excerpt of kaikki.org's raw wiktextract extraction of English
Wiktionary, https://kaikki.org/dictionary/raw-wiktextract-data.jsonl.gz
(3,082,476,978 bytes gzipped; Last-Modified 2026-10-30, the enwiktionary
dump of 2026-10-01), cut 2026-12-23 from a held copy of that file. The
Hungarian index, https://kaikki.org/dictionary/Hungarian/, states "72,929 distinct words"; the same extraction carries 78,895 records
whose top-level `lang_code` is `hu`.

## Delivery grains

The raw extraction is one JSONL of every language, one wiktextract record
per line (a word × part of speech × etymology section). The wiktextract
module splits it by `lang_code`; this shelf reads the `hu` split as its
ONE document (a dictionary shelf) and each record as an entry. Records of
other languages are not this shelf's grain (they route to their own
shelves or nowhere).

Inside the split, one grain is REJECTED by rule: the form-of-only record
(an inflected form whose every sense carries `form_of` → its lemma) —
37,136 of the 78,895 Hungarian records. The shelf opts into the family's
form-of rule, counts them as skipped by rule with one aggregated note and
mints none. A record mixing lemma and form-of senses is kept whole.

## Cut

3 complete JSONL lines, byte-verbatim in dump order: lines 65, 141 and 492
of the `hu` split — the records whose `word` is mi · bakter · mik, chosen
by rule: the first record under 6,000 bytes with a gloss and an inherited,
derived or borrowed etymon, the first other record under 15,000 bytes with
a worded descendant (a missing role falls back to the next glossed record
under 6,000 bytes), and the first form-of-only record of the first lemma
(`mik`, pronoun, "nominative plural of mi" — the rejected-grain specimen,
added 2026-12-24).

## Refresh

Re-split the held dump (`Wiktextract::Split` with code `hu`, or any
top-level `lang_code` filter) and take the lines named above; the line
numbers hold for the 2026-10-30 extraction only.
