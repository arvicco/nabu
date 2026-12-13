---
title: "Twenty-four dictionaries, Middle High German with lemmas, and gold counted once"
date: 2026-12-13 00:00:00 +0000
description: >-
  Two windows of work: Du Cange, Georges, Bailly, Jastrow, the full
  Brown–Driver–Briggs and nineteen more dictionaries; 658 Middle High
  German texts with lemmas and concept links; every medieval Castilian
  Bible, Old Occitan from seventeen manuscripts, the Würzburg glosses
  and the early Irish glossaries; the Classical Armenian Bible complete;
  the Hittite corpus, the Ugaritic tablets and the Slavic treebank at
  their new releases; and hand-annotated sentences counted once, and
  only when they are the same text.
---

Two development windows since the last note — the library stands at
**{{ site.data.census.documents_display }} documents /
{{ site.data.census.passages_display }} passages** across
{{ site.data.census.live_sources }} live sources (as of
{{ site.data.census.as_of }}).

**Latin and Greek dictionaries.** Du Cange's Glossarium of medieval
and late Latin in Favre's edition (90,388 entries, with its Old French
glossary of 24,223), the standard dictionary for any charter or
chronicle; Georges' Latin–German Handwörterbuch of 1913; the Latin
lexicon of the English Wiktionary; and Bailly's Greek–French
dictionary in the Bailly 2020 revision (110,624 entries), a third
large Greek dictionary beside Liddell–Scott–Jones. With them come the
Middle Liddell, Smith's dictionaries of Antiquities, of Geography and
of Biography and Mythology, and Abbott-Smith's Manual Lexicon of the
Greek New Testament, whose 37,346 references open the verses.

**Hebrew and Aramaic.** The full Brown–Driver–Briggs with its Aramaic
part — its 136,000 Bible references open the Masoretic text —
Jastrow's dictionary of the Targumim, Talmud and Midrash, Klein's
etymological dictionary of Hebrew, Radak's medieval Book of Roots with
Elias Levita's sixteenth-century notes on it, Krupnik and Silbermann's
Dictionary of the Talmud, and Ben-Yehuda's Dictionary of Ancient and
Modern Hebrew. All eight are read from Sefaria's public data.

**Germanic and Iranian.** Clark Hall's Concise Anglo-Saxon Dictionary,
Mayhew and Skeat's Concise Dictionary of Middle English, Lübben and
Walther's Middle Low German Handwörterbuch, Kalkar's dictionary of
older Danish, Fritzner's dictionary of Old Norse, and Bartholomae's
Altiranisches Wörterbuch for Avestan and Old Persian.

**Middle High German, annotated.** The text corpus of the
Mittelhochdeutsche Begriffsdatenbank in Salzburg: 658 texts in their
standard editions, 1.5 million lines — the Kaiserchronik, Iwein,
Parzival, Tristan, the Nibelungenlied in four editions, the Minnesang,
the short verse tales, sermons and law books, down to
fifteenth-century cookbooks. Four words in five carry a dictionary
form and a part of speech, and most of those a sense tied to the
project's system of concepts. The lemmas are held as machine-made:
the deposit describes a partly automatic pipeline. Nine texts whose
editions are under copyright restrictions are left out.

**Medieval Romance and Irish.** Every surviving medieval Castilian
translation of the Bible in palaeographic transcription — 456
manuscript books, 215,662 verses, aligned verse by verse with the
library's other Bibles. Old Occitan from seventeen manuscripts —
Flamenca, the Leys d'amors, the Song of the Albigensian Crusade —
now dated, and six of them placed, from their holding libraries'
catalogues. The Old Irish glosses on the Pauline epistles in the
Würzburg codex, with their Latin and English; and Sanas Cormaic and
the other early Irish glossaries in eighteen versions.

**Armenian.** The thirteen fifth-century Classical Armenian authors,
and the Classical Armenian Bible now complete: 75 books, 35,347
verses, every word with its dictionary form, tag and English gloss.

**Late Latin.** Nineteen texts of the digilibLT library that its
lemmatized edition does not carry: the bilingual schoolbooks called
Hermeneumata, the Piacenza pilgrim's journey to the Holy Land in both
recensions, Gargilius Martialis on gardens, Julian's Latin Epitome of
Justinian's Novels, Pacatus' panegyric to Theodosius — and a readable
De medicina of Cassius Felix.

**New releases of held corpora.** The Hittite corpus is reloaded at
its current release: 25,287 manuscripts, 433,762 lines. The Copenhagen
Ugaritic Corpus has grown from 279 to 455 tablets, now with the Ras
Ibn Hani texts and with its Hurrian and Akkadian lines marked as
such; the words are divided as on the tablets. The Tromsø Old Russian
and Old Church Slavonic treebank stands at its 2023 release — 53
texts, 45,175 sentences, among them the whole Codex Zographensis and
the Euchologium Sinaiticum. Its upstream renumbered every sentence in
that release, so earlier references to its sentences no longer
resolve. PROIEL gained 303 sentences, mostly Cicero. The Perseus Latin
Dependency Treebank adds hand-annotated trees for twelve Latin works.

**Gold counted once — and only when it is the same text.** Where the
same hand-annotated sentence is held in two sources, its lemmas are
counted once. Until now "the same" meant the same string of five words
or more, which merged things that are not the same: identical verses
in two different Gospel manuscripts, a notary's formula in two
charters, a Homeric line that recurs. The link now needs the same work
in the same witness — shown by shared sentence numbers, work
identifiers or citations, or declared with its evidence — so two
manuscripts of one text count as two attestations, and one treebank
published twice counts as one.

**Under the hood.** An unattended sync no longer walks into an
hour-long pass over the whole index: it stops, says what the pass
would cost and names the one command that runs it. A source newly
marked for Chinese-character search joins that index by itself — the
Korean stone and metal inscriptions, 12,479 documents, are searchable
by any run of characters. The list of paced crawls is a table. Dates
written on single inscriptions and archive entries, not only on whole
documents, reach the timeline. And the classical Arabic dictionaries
of the Hawramani collection are being fetched, entry by entry, over
the next several days.
