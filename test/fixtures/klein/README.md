# klein fixtures — Klein, A Comprehensive Etymological Dictionary of the Hebrew Language, as Sefaria serves it

Real upstream sample from **Sefaria's public MongoDB dump**. Every kept
document is **byte-verbatim** upstream BSON; only the document SET was
trimmed, dump order kept.

- **Upstream:** https://storage.googleapis.com/sefaria-mongo-backup/dump_small.tar.gz
- **Retrieved:** 2026-12-13 (2,720,502,501 bytes, Last-Modified 2026-12-12;
  re-cut daily). Members read: `./dump/sefaria/lexicon_entry.bson`
  (196,698,901 bytes, 130,495 documents across eleven lexicons) and
  `./dump/sefaria/lexicon.bson`.
- **Kept** in `lexicon_entry.bson`: the "Klein Dictionary" entries A00027
  אבה (Bible references, etymology, derivatives), A00206
  אֶגִיפְּטוֹלוֹגְיָה (a foreign word, FW), B00612 בָּלוּל, B00613 בָּלוּם (per-sense
  period labels PBH/NH) — and ONE rejected-grain specimen: the "Krupnik
  Dictionary" document KRU00001 אא״א (another lexicon, not taken).
  `lexicon.bson` holds the one "Klein Dictionary" lexicon record, verbatim.
- **Licence:** Sefaria's version record (read 2026-12-13,
  https://www.sefaria.org/api/texts/versions/Klein_Dictionary):
  versionTitle "Carta Jerusalem; 1st edition, 1987", license "CC-BY-NC",
  digitizedBySefaria true → class `nc`; credit Sefaria and Carta
  Jerusalem.
- **Full count:** 31,111 "Klein Dictionary" documents in the dump (rid
  unique), all parse.

## Delivery grains

As for `bdb` (see test/fixtures/bdb/README.md): the per-entry API, the
index front matter (the "Klein Dictionary" index's Preface, Introduction,
Notes on Usage, Transliteration Rules, Symbols, Authors and Abbreviations
nodes) and the dump's `lexicon_entry` collection. The adapter takes the
collection's "Klein Dictionary" documents (one document = one entry);
every other lexicon's documents are REJECTED by rule — the specimen above
is counted skipped-by-rule.
