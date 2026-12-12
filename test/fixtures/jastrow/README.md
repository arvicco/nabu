# jastrow fixtures — Jastrow, A Dictionary of the Targumim, the Talmud Babli and Yerushalmi, and the Midrashic Literature, as Sefaria serves it

Real upstream sample from **Sefaria's public MongoDB dump**. Every kept
document is **byte-verbatim** upstream BSON; only the document SET was
trimmed, dump order kept.

- **Upstream:** https://storage.googleapis.com/sefaria-mongo-backup/dump_small.tar.gz
- **Retrieved:** 2026-12-13 (2,720,502,501 bytes, Last-Modified 2026-12-12;
  re-cut daily). Members read: `./dump/sefaria/lexicon_entry.bson`
  (196,698,901 bytes, 130,495 documents across eleven lexicons) and
  `./dump/sefaria/lexicon.bson`.
- **Kept** in `lexicon_entry.bson`: the "Jastrow Dictionary" entries
  A00016 אֵב (label "b. h.", alternative headwords, numbered senses),
  A00017 אַבָּא I (label "ch. = h.", a homograph numeral, Talmud, Targum and
  Esther references), A00025 אֲבַב (label "ch."), A01814 אֲלוּמָּא (Aramaic
  whose plural carries pointing NFC would reorder; its label links the
  next word), A03033 אֲרוֹמִי (label "h.") — and ONE rejected-grain
  specimen: the "Halachic Terminology" document אשם (another lexicon, not
  taken). `lexicon.bson` holds the one "Jastrow Dictionary" lexicon
  record, verbatim.
- **Licence:** Sefaria's version record (read 2026-12-13,
  https://www.sefaria.org/api/texts/versions/Jastrow): versionTitle
  "London, Luzac, 1903", license "Public Domain", digitizedBySefaria true
  → class `open`; credit Sefaria.
- **Full count:** 32,512 "Jastrow Dictionary" documents in the dump (rid
  unique), all parse (29,400 heb, 3,112 arc).

## Delivery grains

As for `bdb` (see test/fixtures/bdb/README.md): the per-entry API (32,512
requests for this lexicon — about 45 hours at one request per five
seconds), the index front matter (the "Jastrow" index's Preface and
abbreviation lists) and the dump's `lexicon_entry` collection. The
adapter takes the collection's "Jastrow Dictionary" documents (one
document = one entry); every other lexicon's documents are REJECTED by
rule — the specimen above is counted skipped-by-rule.
