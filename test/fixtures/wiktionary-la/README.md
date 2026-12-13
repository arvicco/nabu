# wiktionary-la fixture

Trimmed REAL excerpt of kaikki.org's raw wiktextract extraction of English
Wiktionary, https://kaikki.org/dictionary/raw-wiktextract-data.jsonl.gz
(3,082,476,978 bytes gzipped; Last-Modified 2026-10-30, the enwiktionary
dump of 2026-10-01), cut 2026-12-13 from a held copy of that file. The
Latin index, https://kaikki.org/dictionary/Latin/, states "All word forms
(843306 distinct words)"; the same extraction carries 893,463 records
whose top-level `lang_code` is `la`.

## Delivery grains

The raw extraction is one JSONL of every language, one wiktextract record
per line (a word × part of speech × etymology section). The wiktextract
module splits it by `lang_code`; this shelf reads the `la` split as its
ONE document (a dictionary shelf) and each record as an entry. Records of
other languages are not this shelf's grain (they route to their own
shelves or nowhere).

Inside the split, one grain is REJECTED by rule: the form-of-only record
(an inflected form whose every sense carries `form_of` → its lemma) —
838,821 of the 893,463 Latin records. The shelf opts into the family's
form-of rule, counts them as skipped by rule with one aggregated note and
mints none. A record mixing lemma and form-of senses is kept whole.

## Cut

Three complete JSONL lines, byte-verbatim in dump order: lines 175, 2,501
and 18,955 of the `la` split — the `euro` noun record (one form-of sense,
"dative/ablative singular of eurus", and one lemma sense, "Euro (monetary
unit)": the first mixed record under 4,000 bytes), the `amicus` noun
record (glossed, with etymons and descendants: the probe lemma) and the
`amici` noun record (form-of only, "inflection of amīcus": the probe
lemma's first form-of record — the rejected-grain specimen).

## Refresh

Re-split the held dump (`Wiktextract::Split` with code `la`, or any
top-level `lang_code` filter) and take the lines whose `word` is `euro`
(pos noun), `amicus` (pos noun) and `amici` (pos noun); the line numbers
hold for the 2026-10-30 extraction only.
