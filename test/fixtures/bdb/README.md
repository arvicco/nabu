# bdb fixtures — Brown–Driver–Briggs (1906), the full text as Sefaria serves it

Real upstream sample from **Sefaria's public MongoDB dump**. Every kept
document is **byte-verbatim** upstream BSON (length prefix through the
closing NUL); only the document SET was trimmed, dump order kept.

- **Upstream:** https://storage.googleapis.com/sefaria-mongo-backup/dump_small.tar.gz
- **Retrieved:** 2026-12-13 (2,720,502,501 bytes, Last-Modified 2026-12-12;
  re-cut daily by Sefaria's own upload job). Members read:
  `./dump/sefaria/lexicon_entry.bson` (196,698,901 bytes, sha256
  `b362d70b…551761`, 130,495 documents across eleven lexicons) and
  `./dump/sefaria/lexicon.bson` (the lexicon records).
- **Kept** in `lexicon_entry.bson`: the "BDB Dictionary" entries BDB00001
  א, BDB00002 אָב (a cross-reference only), BDB00201 אָוָה (Piel and
  Hithpael stems, verse references), BDB00567 אַלּוּף² (a chapter-level
  reference), BDB05717 מָצַץ (body pointing that is not NFC-stable) — and
  ONE rejected-grain specimen: the first "BDB Augmented Strong" document
  (אָב), which has no `rid`. `lexicon.bson` holds the one "BDB Dictionary"
  lexicon record, verbatim.
- **Licence:** Sefaria's version record for the index (read 2026-12-13,
  https://www.sefaria.org/api/texts/versions/BDB): versionTitle "A Hebrew
  and English lexicon of the Old Testament, by Francis Brown. With the
  co-operation of S. R. Driver and Charles A. Briggs. Oxford, 1906",
  license "Public Domain" → class `open`; credit Sefaria.
- **Full count:** 11,015 "BDB Dictionary" documents in the dump (rid
  unique), all parse.

## Delivery grains

Sefaria serves its lexicons (1) one entry per API request
(`/api/words/<word>`, `/api/lexicon-entry/<lexicon>/<headword>`), (2) the
index front matter (Preface, Abbreviations) as JaggedArray text nodes of
the "BDB" index, and (3) every entry of every lexicon in the dump's
`lexicon_entry` collection. The adapter takes (3) and keeps this
lexicon's entries (one document = one entry); the other lexicons' entries
are REJECTED by rule — "BDB Augmented Strong" (8,674 documents) is the
openscriptures Strong's file that `hebrew-lexicon` already holds, pinned
here as the specimen and counted skipped-by-rule; (2) is front matter, not
entries; (1) is the same entries one request at a time. The Sefaria-Export
bucket carries the index schemas but no lexicon entries.
