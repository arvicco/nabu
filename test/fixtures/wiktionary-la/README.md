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
shelves or nowhere); there is no rejected grain inside the split. A
form-of record (an inflected form whose senses carry `form_of` → its
lemma) is an entry like any other under the family rule; 838,821 of the
893,463 Latin records are form-of only.

## Cut

Two complete JSONL lines, byte-verbatim in dump order: lines 2,501 and
18,955 of the `la` split — the `amicus` noun record (glossed, with
etymons and descendants) and the `amici` noun record (a form-of record,
"inflection of amīcus"), chosen by rule: the probe lemma and its first
form-of record.

## Refresh

Re-split the held dump (`Wiktextract::Split` with code `la`, or any
top-level `lang_code` filter) and take the two lines whose `word` is
`amicus` (pos noun) and `amici` (pos noun); the line numbers hold for the
2026-10-30 extraction only.
