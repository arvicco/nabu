---
title: How Nabu compares
permalink: /compare/
description: >-
  Nabu beside six tools a reader of ancient texts may already use: Perseus
  and the Scaife Viewer, Oracc, the TLG, Sketch Engine, CLTK and Logeion.
  What each does that Nabu does not, and the reverse, read from each tool's
  own pages and dated.
---

Nabu is not a replacement for the tools below, and several of them are
where the texts it holds were made. This page says, tool by tool, what each
one does that Nabu does not, and what Nabu does that it does not, so that a
reader can choose, or use both.

**How this page was written.** What it says about the other tools comes
from their own public pages, read on 27 December 2026 (each section links
the pages read), and from a re-reading of their documentation made on
25 December 2026. Where a tool's site answered with a bot check, the page
says so and claims nothing it could not read. What it says about Nabu was
checked by running the command shown, on the maintainer's library, on the
same day. The tools change; if a line here has gone out of date,
[say so](https://github.com/arvicco/nabu/issues/new) and it will be
corrected.

## Perseus and the Scaife Viewer

The [Perseus Digital Library](https://www.perseus.tufts.edu/hopper/) at
Tufts edits and publishes Greek and Latin texts with English translations;
the [Scaife Viewer](https://scaife-viewer.org/), its newer reading
environment, is built on the Canonical Text Services model and is open
source. (Scaife's own reading site served a bot check on 27 December 2026;
this section rests on the Perseus home page and the Scaife Viewer project
page.)

**What it does that Nabu does not.** It is a reading environment on the
web: nothing to install, the texts and their translations read in the
browser. It publishes the Greek and Latin editions that other tools, Nabu
among them, take up, and Perseus describes a further reading environment in progress (Beyond
Translation) with alignment of text and translation at the word and phrase
level,
explanations of meter, and recorded performances linked to the text.

**What Nabu does that it does not.** Nabu fetches Perseus's openly
licensed editions onto your own computer and keeps working when you are
offline, or when a site changes. It searches them together with everything
else the library holds, from cuneiform to classical Chinese, under one form
of citation and with the licence class of each passage on every result.
`bin/nabu align "MARK 2.3"` lines up a verse across the Greek editions and
the Latin, Gothic, Armenian, Slavonic and Old English versions held;
`bin/nabu define λόγος` opens LSJ with its citations turned into addresses
in your own library, which `bin/nabu show` opens. An AI assistant can read
the same library through a read-only server
([Assistant]({{ '/mcp/' | relative_url }})).

## Oracc

[Oracc](https://oracc.museum.upenn.edu/doc/about/), the Open Richly
Annotated Cuneiform Corpus, is a home for many cuneiform projects, each
built and managed by its own team, with its default content under
CC BY-SA 3.0.

**What it does that Nabu does not.** It is where the editions are made:
projects edit their texts in ATF, lemmatize them and generate glossaries
from the lemmatized words (Akkadian, Sumerian, names), and publish each
corpus with its own portal website
([Visiting Oracc](https://oracc.museum.upenn.edu/doc/help/visitingoracc/)).
Its pages carry short stable URLs for citation, and nothing needs to be
installed to read them.

**What Nabu does that it does not.** Nabu syncs Oracc's openly licensed
projects (the `oracc` source) and reads them beside the other cuneiform
holdings, the CDLI catalogue and the electronic Babylonian Library among
them, and beside every other language in the library, on your own disk.
`bin/nabu search --lemma šarru --count` counts every passage in which
*šarru*, "king", is lemmatized, across all of them at once;
`bin/nabu signs "šar-ru"` reads a transliteration sign by sign, with each
sign's name and cuneiform character. The texts can also be exported with a
manifest of the licence of every source they come from (`bin/nabu export`).

## The TLG

The [Thesaurus Linguae Graecae](https://stephanus.tlg.uci.edu/) at the
University of California, Irvine is a digital library of Greek literature
"from antiquity to the modern era", with its full corpus offered by
subscription and used under the TLG Licence Agreement.

**What it does that Nabu does not.** It holds a corpus of Greek literature
that its licence gives no grant to copy out, which is why Nabu does not
hold it
([FAQ]({{ '/faq/' | relative_url }}#why-is-the-tlg-or-brill-or-another-paywalled-resource-not-included)).
Its documentation describes statistics of a word by century, author, work
and place; one lemma looked up across its lexica at once, the DGE and
Lampe among them, which Nabu does not hold; matching of the phrases two
chosen texts share, by word form or by lemma; and pattern searches in the
manner of regular expressions, where Nabu matches a word only whole or by
its beginning (`μηνι*`) (its help on
[searching](https://stephanus.tlg.uci.edu/helppdf/text.search.pdf),
[statistics](https://stephanus.tlg.uci.edu/helpfiles/statistics.html),
[lexica](https://maximus.tlg.uci.edu/helppdf/lexica.pdf) and
[n-grams](https://stephanus.tlg.uci.edu/helpfiles/ngrams.html)).

**What Nabu does that it does not.** Nabu needs no subscription and no
sign-in, runs on your own computer, and holds Greek beside Latin and the
other languages of the library, so that `bin/nabu align` sets a Greek verse
beside its ancient versions. Every passage carries its licence class, and
the same library answers an AI assistant through a read-only server.

**Where they meet.** Both search by lemma, finding every form of a word
(`bin/nabu search --lemma λόγος`, narrowed by morphology with
`--morph case=dat,number=pl`); both look a word up in several dictionaries
at once (`bin/nabu define λόγος`); both find text one passage shares with
others (`bin/nabu parallels`).

## Sketch Engine

[Sketch Engine](https://www.sketchengine.eu/) is a commercial corpus tool
by Lexical Computing, offered by subscription, with ready-made corpora in
more than a hundred languages, aligned parallel corpora, and tools to build
one's own.

**What it does that Nabu does not.** Word sketches: a word's collocates
grouped by grammatical relation and scored by logDice; word-sketch
differences between two words; term extraction; trends, the words whose
frequency rises or falls over time in a dated corpus; a corpus query
language (CQL); and building a new corpus from the web
([word sketches](https://www.sketchengine.eu/guide/word-sketch-collocations-and-word-combinations/),
[trends](https://www.sketchengine.eu/guide/trends/)).

**What Nabu does that it does not.** Nabu is free and runs offline. It
holds ancient and medieval texts with the lemma annotations their
editions and treebanks publish, kept apart from machine lemmatization as
[gold and silver]({{ '/glossary/' | relative_url }}#gold-and-silver); a
search can say which date of a document it limits by, the date of the
object or the date the work was composed (`--date-basis artifact`). Its
dictionaries are linked to the texts: `bin/nabu define λόγος` turns LSJ's
citations into passages held. Every passage carries the licence class of
its source.

**Where they meet.** Nabu has a smaller corpus linguist's bench of its
own, read from its lemma index: `bin/nabu collocates λόγος --lang grc`
ranks collocates by logDice (counted by passage, not by a window of
words, and without grammatical relations), `bin/nabu keywords --lang grc
--century -5 --against 2` compares the Greek of two centuries by
log-likelihood, as Sketch Engine compares a corpus with a reference
corpus, and `bin/nabu concord` sorts, samples and exports a
concordance.

## CLTK

The [Classical Language Toolkit](https://docs.cltk.org/) is "a Python
library offering natural language processing (NLP) for pre-modern
languages", under the MIT licence.

**What it does that Nabu does not.** It analyses any text you give it:
`NLP("lati1261").analyze("Gallia est omnis divisa in partes tres.")`
returns each word with its lemma, part of speech and morphology, and its
default backend (Stanza) also gives dependency syntax. It runs inside your
own Python programs, and can also use large language models, in the cloud
or local, as backends ([Quickstart](https://docs.cltk.org/quickstart/)).

**What Nabu does that it does not.** CLTK is a toolkit for a programmer;
Nabu is a library of texts for a reader. Nabu fetches the corpora
themselves, keeps them with their licences and their upstream addresses,
and answers questions from the command line, in the browser
([Nabu Server]({{ '/server/' | relative_url }})) or through an AI
assistant, with no programming. The lemma annotations it searches are
those the editions and treebanks publish, with machine lemmatization added
only where none exists and marked as silver. Nabu does not analyse text
typed into it.

## Logeion

Logeion, at the University of Chicago, is a dictionary site for Greek and
Latin, on the web and as a phone app. Its own pages
(logeion.uchicago.edu) served a bot check when they were read on
27 December 2026 and on 25 December, so this section says only what its
sister site at Chicago,
[Perseus under PhiloLogic](https://perseus.uchicago.edu/), states: that
for the reference works it recommends "going straight to Logeion on the
web or in an app", and that Woodhouse's dictionary is found in Logeion's
Retro section.

**What it does that Nabu does not.** It is a dictionary site on the web
and an app on the phone: nothing to install or sync, and a word can be
looked up wherever one is reading.

**What Nabu does that it does not.** Nabu's dictionaries sit beside the
texts on your own disk, read offline, and are not limited to Greek and
Latin: `bin/nabu define λόγος` answers from every
dictionary shelf the library holds for the word, with LSJ's citations
turned into addresses of passages held (opened with `bin/nabu show`), and
`bin/nabu define virtus` looks a word up in every language whose
dictionaries carry it. The same word can then be searched by lemma in the
texts (`bin/nabu search --lemma`).

## What Nabu is not

Nabu is operated from the command line, or read through
[Nabu Server]({{ '/server/' | relative_url }}) in your own browser once it
is installed; it has no public website to search. It holds only what
can be fetched under an open or research licence, and each shelf must be
synced before it can be read. It does not edit texts: it keeps each
edition as its editors published it, and takes up their corrections at
the next sync. Terms
used on this page are explained in the
[Glossary]({{ '/glossary/' | relative_url }}).
