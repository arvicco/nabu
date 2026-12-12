# sefer-hashorashim fixtures — Radak, Sefer HaShorashim (Berlin, 1847), as Sefaria serves it

Real upstream sample from **Sefaria's public MongoDB dump**. Every kept
document is **byte-verbatim** upstream BSON; only the document SET was
trimmed, dump order kept.

- **Upstream:** https://storage.googleapis.com/sefaria-mongo-backup/dump_small.tar.gz
- **Retrieved:** 2026-12-13 (2,720,502,501 bytes, Last-Modified 2026-12-12;
  re-cut daily). Members read: `./dump/sefaria/lexicon_entry.bson`
  (196,698,901 bytes, 130,495 documents across eleven lexicons) and
  `./dump/sefaria/lexicon.bson`.
- **Kept** in `lexicon_entry.bson`: the "Sefer HaShorashim" entries A001
  אבב (a Talmud parallel, Chullin 58a), A004 אבח, A011 אגד (a Mishnah
  parallel) — and ONE rejected-grain specimen: the "Animadversions by
  Elias Levita on Sefer HaShorashim" document A02 אבד (Levita's
  16th-century glosses, a separate lexicon under the same Sefaria index).
  `lexicon.bson` holds the one "Sefer HaShorashim" lexicon record,
  verbatim.
- **Licence:** Sefaria's version record (read 2026-12-13,
  https://www.sefaria.org/api/texts/versions/Sefer_HaShorashim):
  versionTitle "Sefer HaShorashim, Berlin 1847", license "Public Domain" →
  class `open`; credit Sefaria.
- **Full count:** 2,101 "Sefer HaShorashim" documents in the dump (rid
  unique), all parse.

## Delivery grains

As for `bdb` (see test/fixtures/bdb/README.md): the per-entry API, the
index's text nodes (Introduction; the Biblical Aramaic part, keyed by
book — Genesis, Jeremiah, Daniel, Ezra; Conclusion — JaggedArray texts,
not lexicon entries) and the dump's `lexicon_entry` collection. The
adapter takes the collection's "Sefer HaShorashim" documents (one
document = one root entry); every other lexicon's documents are REJECTED
by rule — Levita's Animadversions (501 documents) included, the
specimen above counted skipped-by-rule.
