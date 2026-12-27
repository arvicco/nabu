---
title: Glossary
permalink: /glossary/
description: >-
  The few house terms the Nabu site and its commands use, each in a short
  paragraph with the command that shows it: lemma, gold and silver, lect,
  URN, witness, desk, licence class.
---

The pages of this site and the output of the commands use a few words in a
sense of their own. Each is explained here once, with a command that shows
it on your own library. The six words the first sync prints (source,
shelf, passage, core group, desk, licence class) are also explained in
step 3 of the [Quickstart]({{ '/quickstart/' | relative_url }}#3-sync-the-starter-shelf).

## Lemma

The dictionary form of a word: *λέγω* for λέγουσι, εἶπας and εἰπεῖν;
*sum* for est and fuit. Where a text has been annotated word by word, each
word carries its lemma, and a search by lemma finds every inflected form at
once, including forms that share no letters with the dictionary form,
which a search by spelling cannot reach. `bin/nabu search --lemma λέγω`
searches by lemma; `bin/nabu lemma λέγω` prints the word's card: the
centuries in which it is attested, its rate per million words in each, and
the sources that hold it. Lemmas are either [gold or silver](#gold-and-silver).

## Gold and silver

How far a [lemma](#lemma) annotation can be trusted. **Gold** annotations
were made or checked by scholars: the treebanks (PROIEL, the Perseus and
other dependency treebanks) and the lemmatized editions that publish their
annotation. **Silver** annotations were made by a program, a lemmatizer
run over texts that have no gold annotation, and are right most of the
time but not always. The two are kept apart: a search by lemma lists the
gold hits before the silver ones, the lemma card counts them in separate
rows, and `--gold-only` keeps a search to gold alone.

## Lect

A language, or one stage or variety of a language, as a historical
linguist would name it: Ancient Greek (`grc`) and, under it, Koine Greek
(`grc:koi`); Latin (`lat`) and Medieval Latin (`lat:med`). The library reads the language of each passage as a lect,
and the lects form a tree, so a search with
`--lect lat:med` keeps to Medieval Latin while `--lect lat` takes Latin in
all its stages. The tree is kept in its own registry,
[nabu-lects](https://arvicco.github.io/nabu-lects), with a note on each
stage; `bin/nabu language grc` prints what the library holds for a code
and how its collections read it.

## URN

The permanent address of a passage or a document in the library. Nabu's
own form is `urn:nabu:` followed by the source, the document and the
passage: `urn:nabu:proiel:greek-nt:6563` is Mark 2.3 in the PROIEL Greek
New Testament. Where the upstream edition already has a standard address,
such as the CTS URNs of the Perseus texts
(`urn:cts:greekLit:tlg0012.tlg001.perseus-grc2:1.1` is the first line of
the *Iliad*), that address is kept. Every result prints its URN;
`bin/nabu show URN` opens the passage and `bin/nabu cite URN` gives a
citation for it. A URN stays the same when the library is rebuilt.

## Witness

One copy of a text that can be lined up with the others verse by verse:
an edition, a translation or a single manuscript. The Greek New Testament
of the SBL edition, Jerome's Vulgate, the Gothic Bible and the Old English
West-Saxon Gospels are four witnesses of the same Gospels.
`bin/nabu align "MARK 2.3"` prints the verse in every witness that has it,
counts how many of the registered witnesses attest it, and counts those
that do not (a manuscript that breaks off before the verse, a version of
one epistle only), naming the first few; `--long` names them all.

## Desk

A grouping of the library's sources by field of study, for one kind of
scholar: the Classicist's desk, the Assyriologist's, the Sinologist's.
A source can sit on several desks. Each desk has a page of its own
([Research desks]({{ '/axis/' | relative_url }})) with its main holdings,
walk-throughs and commands. The command line calls a desk an *axis*:
`bin/nabu axis celtic` prints the Celticist's desk, and
`bin/nabu enable celtic` puts its sources on your library's list.

## Licence class

The licence of a text, reduced to one of six labels, carried by every
passage and printed beside every result (the command line spells it
`license`): `open` (public domain or CC0), `attribution` (CC BY and
CC BY-SA), `odbl` (the Open Database License), `nc` (non-commercial),
`research_private` (personal research only, hidden from AI assistants
unless they ask for it) and `restricted` (an unfamiliar licence, held back
until someone has read it). A search can be kept to one class with
`--license`. What each class lets you do with a quotation is on
[Cite and reuse]({{ '/cite/' | relative_url }}); the terms of each source
are on [Sources]({{ '/sources/' | relative_url }}).
