---
title: "Inscriptions of the empire, the oldest Germanic, the Nordic shelf — and a library that moves house"
date: 2026-12-10 00:00:00 +0000
description: >-
  Eleven windows of work: the Latin inscriptions of the Roman empire and
  the Christian inscriptions of Rome; Gothic, Old High German, Old
  English and the sagas; Coptic magic and Middle Kingdom names; Danish,
  Swedish and Faroese from the charters to Kierkegaard, and Ibsen; long
  operations that run on their own; and the whole library carried to
  another machine on a drive.
---

Eleven development windows since the last note — the library stands at
**{{ site.data.census.documents_display }} documents /
{{ site.data.census.passages_display }} passages** across
{{ site.data.census.live_sources }} live sources (as of
{{ site.data.census.as_of }}).

**The Latin inscriptions of the empire.** The Epigraphik-Datenbank
Clauss-Slaby, in the open research dump prepared by the SDAM project at
Aarhus: 513,781 inscriptions, each with its find-spot and province.
Beside it the Epigraphic Database Bari — 40,760 Christian inscriptions
of Rome from the catacombs and basilicas — and four regional corpora
in EpiDoc: Roman Cyrenaica, Roman Tripolitania, the U.S. Epigraphy
Project and the Ashmolean's Latin inscriptions. Greek and Latin in all
of them sit on their period stages by the editors' own dating.

**The oldest Germanic.** The Gothic Bible of Wulfila, joined verse by
verse to the New Testament alignment. The Referenzkorpus Altdeutsch —
Old High German and Old Saxon of c. 750–1050, 127 texts
with lemma, inflection and a modern German gloss for every word, staged
by dialect. The York corpora of Old English prose and poetry with their
syntactic trees, on the Helsinki periods. IcePaHC and the saga corpus
for Icelandic from the twelfth century on; the Indiana Parsed Corpus
of Historical High German (145 texts, 1050–1950); and 4,969 English letters of 1410–1681 from the
Parsed Corpus of Early English Correspondence.

**Middle English verse, and the Qurʾān as issued.** The Parsed Corpus
of Middle English Poetry (57 poems) and the Tanzil text of the Qurʾān,
kept byte for byte as its licence requires.

**Egypt, from the Middle Kingdom to the Coptic magicians.** Kyprianos —
355 Coptic magical texts with English translations and a catalogue of
1,058 manuscripts; the Persons and Names of the Middle Kingdom, 18,666
inscriptions with 60,478 attestations of named people; the colophons of
Coptic manuscripts from the PAThs atlas; all 6,800 signs of the JSesh
hieroglyphic repertoire on the sign card. Coptic documents in
Fayyumic, Akhmimic, Lycopolitan and Mesokemic now sit on their own
dialects.

**Latin poetry and Greek trees.** Musisque Deoque — Latin verse from
its beginnings to the seventh century, 642 works — and the 77,899
hand-annotated sentences of the GLAUx Greek treebank, now counted as
gold. A sentence held in more than one treebank is counted once in
every frequency table.

**The Nordic shelf.** The Archive of Danish Literature (161 volumes),
Kierkegaard's writings in the Copenhagen edition (211 texts), 858
Danish and Norwegian novels of 1870–1899, the Swedish medieval charters
(12,169 documents of 832–1526, in Latin, Old
Swedish, German and Norwegian), Early Modern Swedish from
the Vasa Bible to Bellman, and the first Faroese in the library — three
Gospel and Acts translations with their trees. Middle Norwegian, Late
Modern Swedish and Faroese are new stages in the language registry.

**Ibsen.** Henrik Ibsens skrifter, the University of Oslo's scholarly
edition, in the text the edition establishes: every play from Catilina
(1850) to Når vi døde vågner (1899), with the revised versions and the
unfinished drafts as texts of their own; 262 poems; and 2,428 letters,
each with its recipient, its place of writing and its date. It is the
first Norwegian in the library later than 1700, in Ibsen's own
spelling as it changed around 1870.

**Early print, read page by page.** e-rara, the Swiss libraries'
platform for early printed books, is held whole: 19,702 titles with
their page text, each page labelled by its own script. The Wellcome
Collection's early printed medicine grew to 26,014 volumes. Fifty-nine
printed Ottoman books joined the Turkic shelf.

**Long operations run on their own.** `nabu runs` starts, stops and
watches every long operation — a paced crawl, a load, an embedding
pass — as one detached run with a written approval and a card that
records how it ended; `nabu runs roster` lists every paced crawl the
library knows, with its position. Text a crawl has fetched now loads by
itself, at the crawl's end and at intervals in a long one, so nothing
sits on disk unread.

**A load adds; it no longer rebuilds.** Loading new documents into a
large source used to rewrite that source's whole share of the search
index — and, past a million rows, the whole index: an hour and a
quarter for one source. The index now compares the catalogue with its
own record of every row and writes only what was added or changed, and
the time printed before a load is scaled to what the load will add.

**Moving the library to another machine.** A library is two things:
what was fetched and decided, which cannot be regenerated, and the
database, which can. `nabu reconstruct backupset --whole --export`
copies the first to a drive — every source tree, the owner's rulings
and shelves, the semantic vectors — with one live line showing bytes,
rate and time left, and a record of every file's digest.
On the other machine, in a fresh
clone, one command — `nabu reconstruct receive` — checks the drive's
copy against the record, copies it in, checks it again and prints the
three steps that remain: install the tools, rebuild the database,
verify. The same commands move a chosen set of
sources. The [Tools page]({{ '/tools/' | relative_url }}) has a new
Maintenance section that walks through these operations.

**Examples.** The [examples page]({{ '/examples/' | relative_url }})
gained walk-throughs for the Germanist and the Scandinavist.
