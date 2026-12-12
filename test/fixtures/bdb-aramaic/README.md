# bdb-aramaic fixtures — Brown–Driver–Briggs (1906), the Aramaic part, as Sefaria serves it

Real upstream sample from **Sefaria's public MongoDB dump**. Every kept
document is **byte-verbatim** upstream BSON; only the document SET was
trimmed, dump order kept.

- **Upstream:** https://storage.googleapis.com/sefaria-mongo-backup/dump_small.tar.gz
- **Retrieved:** 2026-12-13 (2,720,502,501 bytes, Last-Modified 2026-12-12;
  re-cut daily). Members read: `./dump/sefaria/lexicon_entry.bson`
  (196,698,901 bytes, 130,495 documents across eleven lexicons) and
  `./dump/sefaria/lexicon.bson`.
- **Kept** in `lexicon_entry.bson`: the "BDB Aramaic Dictionary" entries
  BDBA0006 אֶ֫בֶן, BDBA0008 אֱדַ֫יִן, BDBA0014 אוה — and ONE rejected-grain
  specimen: the "BDB Dictionary" document BDB00002 אָב (the Hebrew part,
  its own shelf `bdb`). `lexicon.bson` holds the one "BDB Aramaic
  Dictionary" lexicon record, verbatim.
- **Licence:** Sefaria's version record (read 2026-12-13,
  https://www.sefaria.org/api/texts/versions/BDB_Aramaic): the 1906 Oxford
  versionTitle, license "Public Domain" → class `open`; credit Sefaria.
- **Full count:** 863 "BDB Aramaic Dictionary" documents in the dump (rid
  unique), all parse.

## Delivery grains

As for `bdb` (see test/fixtures/bdb/README.md): the per-entry API, the
index front matter (the "BDB Aramaic" index's Abbreviations node) and the
dump's `lexicon_entry` collection. The adapter takes the collection's
"BDB Aramaic Dictionary" documents (one document = one entry); every
other lexicon's documents are REJECTED by rule — the specimen above is
counted skipped-by-rule.
