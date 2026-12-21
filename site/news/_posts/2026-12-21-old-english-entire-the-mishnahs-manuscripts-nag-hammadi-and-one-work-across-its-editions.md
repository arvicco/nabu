---
title: "Old English entire, the Mishnah's manuscripts, Nag Hammadi in Coptic, and one work across its editions"
date: 2026-12-21 00:00:00 +0000
description: >-
  Two windows of work: the Dictionary of Old English Corpus and the
  Helsinki Corpus; a second Masoretic text, the tagged Hebrew Old
  Testament and the Mishnah read from its manuscripts; the Online
  Critical Pseudepigrapha and every Greek manuscript of Ephesians; the
  Nag Hammadi codices; the Ethiopian manuscript catalogue and Syriaca.org;
  Ur III Sumerian annotated by hand and ten more Oracc projects; the Latin
  Church Fathers, the lost Greek historians and the Diccionario
  Griego–Español; a work registry, citable results, and answers that
  tell the truth.
---

Two development windows since the last note — the library stands at
**{{ site.data.census.documents_display }} documents /
{{ site.data.census.passages_display }} passages** across
{{ site.data.census.live_sources }} live sources (as of
{{ site.data.census.as_of }}).

**Old and Middle English.** The Dictionary of Old English Corpus
(Toronto, 2000): at least one copy of every surviving Old English text,
3,037 texts in
202,251 sentences under Cameron's numbers — all the poetry, Ælfric and
Wulfstan, the Bede, Orosius and Boethius, the Chronicle, the laws, more
than a thousand charters and wills, the glosses, glossaries and
inscriptions. Each text is filed under its Cameron number as a work. Beside
it the Helsinki Corpus of English Texts: 432 samples from the eighth
century to 1710, each with its compilers' header of period, dialect and
text type. Both are held for private research only, as their terms ask.

**Hebrew Bible and rabbinic.** *Miqra according to the Masorah*, which
follows the Aleppo Codex rather than the Leningrad (39 books, 23,211
verses), kept beside the two held Masoretic texts and never merged with
them; and Tyndale House's tagged Hebrew Old Testament (23,213 verses),
every word split into prefix, root and suffix with its Strong's number,
morphology and English gloss. Their brief lexicons come too: 11,682
Hebrew and Aramaic and 11,035 Greek entries. The Digital Mishnah
Project's transcriptions read the Mishnah from its witnesses — the
Kaufmann, Parma and Cambridge codices, Maimonides' autograph, Genizah
fragments, the Naples print of 1492 and the Talmud manuscripts: 614
tractate texts, 37,744 mishnayot, the scribes' deletions and pointing
kept, each witness lined up mishnah by mishnah with the printed text.

**New Testament and early Christian.** The Online Critical
Pseudepigrapha: 143 editions, from 1 Enoch in Gǝʿǝz with the Qumran
Aramaic to Jubilees, the Psalms of Solomon, the Testaments and the
Sibylline Oracles, every variant under its manuscript siglum. And the
International Greek New Testament Project's transcriptions of every
Greek manuscript of Ephesians — 163 manuscripts, 22,820 verse passages,
papyri, majuscules, minuscules and lectionaries as each scribe wrote
them.

**Coptic.** The Nag Hammadi codices as the Sheneset project encodes
them: 56 tractates, 13,300 passages — the Gospels of Thomas, Truth and
Philip, the Apocryphon of John in three copies, the Sethian and Hermetic
texts — mostly Sahidic, with codex I and X in Lycopolitan.

**Ethiopic and Syriac.** The manuscript catalogue of Beta maṣāḥǝft:
20,553 descriptions of Ethiopian and Eritrean manuscripts, 12,625 of
them dated, with the cataloguers' Gǝʿǝz and Amharic quotations —
incipits, colophons, land grants — searchable. And Syriaca.org as a
reference layer: the Syriac Gazetteer's 3,485 places, 3,030 persons and
2,824 works, so a Syriac toponym resolves on the place card and an
author's works are listed with the held ones marked.

**Cuneiform.** The MTAAC gold corpus: 977 Sumerian texts of the Third
Dynasty of Ur, every word with its dictionary form, its segmentation
into stem and morphemes and a grammatical tag; a tablet line held here
and in Oracc counts once. Ten more Oracc projects are loaded — the royal
inscriptions of Sargon II and of Ashurbanipal and his successors, two
volumes of the Astronomical Diaries, the Nineveh Medical Encyclopaedia,
the Old Babylonian Emesal liturgies, the Early Dynastic lexical texts,
the Babylonian topographical texts, the Sealand tablets from Tell Khaiber
and Ludlul bēl nēmeqi — and they become searchable with the next full
pass over the index.

**Latin and Greek.** From the first window: the Latin Church Fathers of
the Vienna corpus (271 editions by 67 authors, Tertullian to Boethius);
every fragment of Ennius, lemmatized by hand (750); LatinNow's 37,106
inscribed objects of the north-western provinces; two Latin WordNets
(15,295 and 74,787 lemmas). For Greek, the Diccionario Griego–Español
(64,373 entries, alpha to ἐπισκήπτω) as a third dictionary beside LSJ
and Bailly; Müller's fragments of the lost Greek historians (552
authors, 10,185 records, each with its quoting author); 558 documentary
papyri and ostraca in hand-made dependency trees; the LiGre bank of
100,200 Greek lemmas; and the streets and houses of Ptolemaic
Pathyris in 374 records. Also the
Parsed Old and Middle Irish Corpus (fourteen texts), the Pali Text
Society's Pali–English Dictionary (15,654 entries), and the Latin
treebank of the CIRCSE centre among the Universal Dependencies
treebanks. The classical core now carries composition dates and kinds:
the Aeneid is dated 70–19 BCE, no longer by its 1881 printing.

**Norwegian.** Bokselskap is now read from the publisher's own files:
449 editions, 613,000 passages, from the medieval ballads and Snorri to
Ibsen, Hamsun and Undset, the letter editions dated by their own
datelines.

**Egyptian signs.** Prompted by a reader, the hieroglyph sign list moved
to Unicode 18.0. Sixteen codes were moved to another codepoint or
dropped there, and the sign card now says so on each of them ("code F10
pointed at U+13108 before Unicode 18"), since counts made under the older
pairing can describe a different sign.

**One work, many editions.** A work registry files every document under
the work its own identifiers name, so `nabu align "Iliad 1.1"` shows
every edition and translation at that line, and `search --by-work` folds
the copies. `nabu cite` prints a passage as a citation in text, BibTeX
or CSL-JSON, with its source's licence, the upstream version and the
library state it came from; `nabu changelog` lists what each sync of a
source added, revised or withdrew; and `nabu backup` keeps verified
generations of the whole library.

**Answers that tell the truth.** A search under a selective filter could
answer "no matches" while matches existed; it now walks on until the
page is full, and `--count` gives the exact total. `--lang` reaches a
language under any of its codes. `define` puts the right entry first,
after an overview of every dictionary that has the word. `parallels` and
`search` fold copies of one passage and put the source before its
quotations. Collation compares witnesses after folding, so case, accents
and breathings no longer count as variants, and spelling-only
differences are shown apart. A wildcard pattern the index cannot
answer is refused, not answered empty. Lemma hits lead with
verified annotation; a concordance keyword is located as a whole word; a
formula is counted once per work; the passage card names the work and
its author; and the language list counts by registry code.

**Under the hood.** A set of research tasks is now run against the live
library by machine at the close of every development window, each answer checked against what it
should say. A new coverage table measures the library against ISO
639-3's 215 historical languages. And a paced crawl that loses the
network waits for it to come back instead of stopping.
