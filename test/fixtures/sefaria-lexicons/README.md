# sefaria-lexicons fixtures — the lexicon members of Sefaria's public MongoDB dump

Real upstream sample for the `sefaria-lexicons` module and the eight
Sefaria lexicon shelves that read it (`bdb-full`, `bdb-aramaic`,
`jastrow`, `klein`, `sefer-hashorashim`, `levita-animadversions`,
`krupnik`, `ben-yehuda-dictionary`). Every kept entry document is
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
- **Kept** in `lexicon_entry.bson` (40 documents; the twelve added on
  2026-12-13 for the last three shelves, and the Jastrow B00752, Klein
  A01840 and Krupnik KRU05571 specimens added the same day, were cut from the same
  held member, the earlier ones byte-identical to it; BDB00018 was cut
  from the held member on 2026-12-28, in its dump position):
  - "BDB Dictionary" BDB00001 א, BDB00002 אָב (a cross-reference only),
    BDB00018 II. אבה (a root entry that is only its etymological note),
    BDB00201 אָוָה (Piel and Hithpael stems, verse references), BDB00567
    אַלּוּף² (a chapter-level reference), BDB05717 מָצַץ (body pointing that
    is not NFC-stable);
  - "BDB Aramaic Dictionary" BDBA0006 אֶ֫בֶן, BDBA0008 אֱדַ֫יִן, BDBA0014 אוה;
  - "Jastrow Dictionary" A00016 אֵב ("b. h."), A00017 אַבָּא I ("ch. = h.",
    a homograph numeral), A00025 אֲבַב ("ch."), A01814 אֲלוּמָּא (Aramaic
    whose plural carries pointing NFC would reorder; its label links the
    next word), A03033 אֲרוֹמִי ("h."), B00752 בִּית (its link to בי"ת is cut
    at the gershayim inside the HTML attribute; the refs list holds the
    whole ref);
  - "Klein Dictionary" A00027 אבה (Bible references, etymology,
    derivatives), A00206 אֶגִיפְּטוֹלוֹגְיָה (FW), A01840 אֶפִּיקוֹרוֹס (its refs list
    names אֶפִּיקוֹרְסִי, which its text never links), B00612 בָּלוּל, B00613 בָּלוּם
    (per-sense period labels);
  - "Sefer HaShorashim" A001 אבב (a Talmud parallel), A004 אבח, A011 אגד
    (a Mishnah parallel);
  - "Animadversions by Elias Levita on Sefer HaShorashim" A01 אבב (a
    Talmud and two verse references, pointing not NFC-stable), A02 אבד,
    A03 אבה — each with its refs-list pointer to the Radak root;
  - "Krupnik Dictionary" KRU00001 אא״א (an abbreviation), KRU00027
    אֶבְגִינוֹס (an alternative headword), KRU00033 אבדוקים (content a bare
    HTML string, a Jerusalem Talmud ref), KRU03036 בְּסַם (two verb stems,
    Targum and Talmud refs, integer sense numbers), KRU03478 בָּתַר (an
    "equals" headword), KRU01819 אָפָר (a Mishnah ref), KRU05571 דָּת (the
    "biblical" flag) — dump order;
  - "Ben Yehuda Dictionary" BY-00002 א"א, BY-00997 אַסִּיר (a footnote, a
    link to אָסִיר), BY-10030 מוֹרֶה I (footnotes carrying links),
    BY-18292 ק"ש (pointing that is not NFC-stable);
  - and one document each of the three lexicons no shelf takes, the
    rejected-grain specimens every shelf counts skipped-by-rule: "BDB
    Augmented Strong" אָב (no rid — the openscriptures Strong's file the
    `hebrew-lexicon` source already holds), "Halachic Terminology" אשם
    (a modern compilation, "Original Sefaria Compilation", Rav Yehoshua
    Kahan), "Kovetz Yesodot VaChakirot" K0233 גירעון כסף (a modern halakhic
    reference work, "Netanya, 2023").
- **Licence** (Sefaria's version records, read 2026-12-13,
  https://www.sefaria.org/api/texts/versions/<index>): BDB, BDB Aramaic
  (the 1906 Oxford versionTitle), Jastrow ("London, Luzac, 1903"), Sefer
  HaShorashim ("Sefer HaShorashim, Berlin 1847" — also the version the
  Levita lexicon record names) and A Dictionary of the Talmud ("A
  dictionary of the Talmud, London, 1927") "Public Domain"; Klein ("Carta
  Jerusalem; 1st edition, 1987") "CC-BY-NC"; Ben Yehuda Dictionary — the
  record's license field is empty, its versionNotes name "the
  public-domain edition of Project Ben-Yehuda", whose page for the
  dictionary (https://benyehuda.org/read/24412) marks it "נחלת הכלל"
  (public domain). The lexicon records in `lexicon.bson` carry names,
  version titles and attributions but no licence field. Credit Sefaria.

## Delivery grains

Sefaria serves its lexicons (1) one entry per API request
(`/api/words/<word>`, `/api/lexicon-entry/<lexicon>/<headword>`; about
120,500 requests for the eight shelves), (2) the indexes' front matter
(Preface, Abbreviations, the Sefer HaShorashim Introduction and Aramaic
part, Ben Yehuda's Prolegomena …) as JaggedArray text nodes, and (3)
every entry of every lexicon in the dump's `lexicon_entry` collection.
The module takes (3) once — the two lexicon members, verbatim; every
other member of the dump is rejected — and each shelf takes its own
lexicon's documents (one document = one entry); the other lexicons'
documents are REJECTED by rule per shelf. (2) is front matter, not
entries; (1) is the same entries one request at a time. The
Sefaria-Export bucket carries the index schemas but no lexicon entries.
