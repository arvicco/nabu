# sefaria-lexicons fixtures — the lexicon members of Sefaria's public MongoDB dump

Real upstream sample for the `sefaria-lexicons` module and the five
Sefaria lexicon shelves that read it (`bdb-full`, `bdb-aramaic`,
`jastrow`, `klein`, `sefer-hashorashim`). Every kept entry document is
**byte-verbatim** upstream BSON (length prefix through the closing NUL);
only the document SET of `lexicon_entry.bson` was trimmed, dump order kept.
`lexicon.bson` is the whole member, verbatim.

- **Upstream:** https://storage.googleapis.com/sefaria-mongo-backup/dump_small.tar.gz
- **Retrieved:** 2026-12-13 (2,720,502,501 bytes, Last-Modified 2026-12-12;
  re-cut daily by Sefaria's own upload job). Members read:
  `./dump/sefaria/lexicon_entry.bson` (196,698,901 bytes, sha256
  `b362d70b…551761`, 130,495 documents across eleven lexicons) and
  `./dump/sefaria/lexicon.bson` (3,649 bytes, sha256 `1429acb9…ffe4dc4`, the
  eleven lexicon records).
- **Kept** in `lexicon_entry.bson` (24 documents):
  - "BDB Dictionary" BDB00001 א, BDB00002 אָב (a cross-reference only),
    BDB00201 אָוָה (Piel and Hithpael stems, verse references), BDB00567
    אַלּוּף² (a chapter-level reference), BDB05717 מָצַץ (body pointing that
    is not NFC-stable);
  - "BDB Aramaic Dictionary" BDBA0006 אֶ֫בֶן, BDBA0008 אֱדַ֫יִן, BDBA0014 אוה;
  - "Jastrow Dictionary" A00016 אֵב ("b. h."), A00017 אַבָּא I ("ch. = h.",
    a homograph numeral), A00025 אֲבַב ("ch."), A01814 אֲלוּמָּא (Aramaic
    whose plural carries pointing NFC would reorder; its label links the
    next word), A03033 אֲרוֹמִי ("h.");
  - "Klein Dictionary" A00027 אבה (Bible references, etymology,
    derivatives), A00206 אֶגִיפְּטוֹלוֹגְיָה (FW), B00612 בָּלוּל, B00613 בָּלוּם
    (per-sense period labels);
  - "Sefer HaShorashim" A001 אבב (a Talmud parallel), A004 אבח, A011 אגד
    (a Mishnah parallel);
  - and one document each of four lexicons no shelf takes, the
    rejected-grain specimens every shelf counts skipped-by-rule: "BDB
    Augmented Strong" אָב (no rid — the openscriptures Strong's file the
    `hebrew-lexicon` source already holds), "Krupnik Dictionary" KRU00001,
    "Halachic Terminology" אשם, "Animadversions by Elias Levita on Sefer
    HaShorashim" A02 אבד.
- **Licence** (Sefaria's version records, read 2026-12-13,
  https://www.sefaria.org/api/texts/versions/<index>): BDB, BDB Aramaic
  (the 1906 Oxford versionTitle), Jastrow ("London, Luzac, 1903") and
  Sefer HaShorashim ("Sefer HaShorashim, Berlin 1847") "Public Domain";
  Klein ("Carta Jerusalem; 1st edition, 1987") "CC-BY-NC". Credit
  Sefaria.

## Delivery grains

Sefaria serves its lexicons (1) one entry per API request
(`/api/words/<word>`, `/api/lexicon-entry/<lexicon>/<headword>`; about
77,600 requests for the five shelves), (2) the indexes' front matter
(Preface, Abbreviations, the Sefer HaShorashim Introduction and Aramaic
part …) as JaggedArray text nodes, and (3) every entry of every lexicon
in the dump's `lexicon_entry` collection. The module takes (3) once —
the two lexicon members, verbatim; every other member of the dump is
rejected — and each shelf takes its own lexicon's documents (one document
= one entry); the other lexicons' documents are REJECTED by rule per
shelf. (2) is front matter, not entries; (1) is the same entries one
request at a time. The Sefaria-Export bucket carries the index schemas
but no lexicon entries.
