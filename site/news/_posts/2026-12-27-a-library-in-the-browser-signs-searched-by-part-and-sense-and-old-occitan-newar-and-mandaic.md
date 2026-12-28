---
title: "A library in the browser, signs searched by part and sense, and Old Occitan, Newar and Mandaic"
date: 2026-12-27 00:00:00 +0000
description: >-
  Three days of work since the last note. Nabu Server, the library in
  one's own web browser, has grown to eight screens. Signs of any
  writing system have a card and can be searched by component, by sense
  and by reading. A result can be saved and run again; plain search
  reads the core of the library and leaves early-modern printed books
  to a flag; a work carries its own date, not its author's lifetime.
  New on the shelves: the troubadour chansonniers and the first
  hand-lemmatised Old Occitan, Newar manuscripts, the Left Ginza in
  Mandaic, the Jain canon, the Babylonian fragment library in full,
  Welsh prose and bardic verse, and New Testament witnesses in Greek,
  Old Latin and Sahidic.
---

Three days since the last note — the library stands at
**{{ site.data.census.documents_display }} documents /
{{ site.data.census.passages_display }} passages** across
{{ site.data.census.live_sources }} live sources (as of
{{ site.data.census.as_of }}).

**Nabu Server: the library in a browser.** `bin/nabu server` opens the
library in one's own web browser, on one's own machine, for readers who
would rather not use a terminal. It now has eight screens: search, read
(with a translation beside the text, the lines around a passage, and a
panel of its parallels, cross-references and the dictionary entries that
cite it), the dictionary, signs, the concordance, a word's descent drawn
as a tree, the lemma page (a word's attestation by century as a chart,
its spellings, its first attestations and the dictionaries that hold
it) and the witnesses of a verse side by side. Every answer shows the
command that gives the same answer in a terminal. The
[Nabu Server page]({{ '/server/' | relative_url }}) walks through each
screen.

**Signs of any writing system.** Every encoded character now has a
card — a rune, an Ugaritic letter, a Linear B sign, not only cuneiform,
hieroglyphs and Han characters — with what its name encodes (a letter's
name and value, a Bennett number), what the English Wiktionary's
Translingual entry says of its descent, and for Han characters their
numbers in Karlgren, Morohashi, the Kangxi dictionary and the Guangyun.
Signs can be searched as well as looked up: every Han character
containing given components, every cuneiform compound containing a
sign, signs by sense across cuneiform, hieroglyphs and Han ("water"),
and Han characters by Cantonese, Korean, Vietnamese, Middle and Old
Chinese reading.

**Questions that now have answers.** A search, a concordance or a lemma
card can be saved under a name and run again later, with the state of
the library it was made on and a list of what changed since
(`--save`, `nabu rerun`). Plain text search reads the core of the
library by default and leaves the printed books of 1500–1800 — nearly
a third of all passages — to `--tier print` or `--tier all`, so that
the Aeneid's first line finds the Aeneid before its quotations in
English print. A work carries its own date where the handbooks give
one (the Aeneid 29–19 BCE, not Vergil's lifetime), and an author's
lifetime is labelled as such. A dictionary lookup by language also
answers from the nearest related language's shelves, labelled. A match
in a snippet is marked with ⟪ ⟫, which no edition uses, in place of
square brackets, which editors do. `search`, `concord`, `lemma`,
`define` and `etym` print JSON on request. A seeded random sample of
passages per century over a whole language, and the rate per million
words of a very frequent word, answer in seconds. The
[Tools page]({{ '/tools/' | relative_url }}) lists every command.

**For assistants.** The read-only server for AI assistants has
nineteen tools; a new one browses a source's documents, authors and
works. Search through it gives totals and pages. The tool descriptions
an assistant reads are less than a third of their former length, with
the full text one call away.

**New on the shelves.**

- *Old Occitan.* The Corpus dell'antico occitano: twenty-two troubadour
  chansonniers in diplomatic transcription, column by column, with the
  poets' rubrics, the vidas and razos, and every poem's number in the
  Bibliographie der Troubadours (CC BY 4.0). And the accounts of the
  consuls of Montferrand, 1273–1319, every word lemmatised by hand
  against the Dictionnaire de l'occitan médiéval — the first
  hand-lemmatised Old Occitan the library holds.
- *Newar.* Thirty-seven manuscripts from the Kathmandu valley typed by
  the volunteers of "Wikisource Loves Manuscript in Nepal", each placed
  on Classical, Middle or modern Newar by its colophon's date; and the
  Berlin Vetāla of 1675, keyed line by line in Newa script.
- *Mandaic.* The Left Ginza in Bogdan Burtea's critical edition
  (Berlin-Brandenburg Academy, 2025), the first edited Mandaic work
  held, with its German translation line for line.
- *Prakrit.* Thirty-eight works of the Śvetāmbara Jain canon in
  Ardhamāgadhī and Jain Māhārāṣṭrī (private research use, by
  permission).
- *Akkadian.* The Babylonian fragment library in full: 39,465
  fragments.
- *Celtic.* Welsh prose of 1300–1425 from 56 manuscripts and the Bardic
  Poetry Database's 1,945 poems (both private research use), CELT,
  Guto'r Glyn and the Old Cornish glossary.
- *The New Testament in its manuscripts.* Greek manuscripts of
  Galatians, Romans and Ephesians, the Old Latin text of Paul in 112
  transcriptions, and Sahidic John and Paul.
- *Armenian.* 2,392 dated inscriptions now stand on Middle Armenian by
  their own dates.
- *Dictionaries.* Fifty-one more dictionary sources, sixteen
  reconstruction shelves, and the Translingual character entries.

**On this site.** A [comparison]({{ '/compare/' | relative_url }}) with
Perseus and Scaife, Oracc, the TLG, Sketch Engine, CLTK and Logeion —
what each does that Nabu does not, and the reverse; a
[glossary]({{ '/glossary/' | relative_url }}); and a Quickstart that
begins with the demo, which needs no install. The cuneiform desk has a
new walk-through: one Akkadian word through the periods.
