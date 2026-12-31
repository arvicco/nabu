---
title: "Cherokee, Old Korean, the Tamil Lexicon, a query by word pattern, and a library rebuilt"
date: 2026-12-31 00:00:00 +0000
description: >-
  Three days' work. New on the shelves: the Cherokee New Testament of 1860
  in Sequoyah's syllabary, the first Old Korean songs, the Madras Tamil
  Lexicon, the Antwerp aldermen's deeds and the witnesses of two Middle
  Dutch poems. A query by word pattern over the treebanks, a label for
  how each text was made, restored readings shown in brackets, Ugaritic
  consonants kept apart, Nabu Server at sixteen screens, and a library
  rebuilt from its sources and checked.
---

The library stands at **{{ site.data.census.documents_display }} documents /
{{ site.data.census.passages_display }} passages** across
{{ site.data.census.live_sources }} live sources (as of
{{ site.data.census.as_of }}).

**New on the shelves.**

- *Cherokee.* The New Testament as the American Bible Society printed it
  in 1860, in the syllabary Sequoyah completed in 1821: all 27 books,
  7,957 verses. It is the library's first Cherokee text and its first
  syllabary; a word typed in either letter case finds its verse.
- *Old Korean.* The Kyunyŏ-jŏn of 1075, with Kyunyŏ's eleven songs on
  Samantabhadra's vows written in hyangchal, Korean in Chinese
  characters. With the fourteen songs of the Samguk yusa, already held
  inside the Chinese Buddhist canon and now marked as Old Korean, they
  are nearly all of Old Korean that survives as connected text.
- *Tamil.* The University of Madras Tamil Lexicon (1924–1936): 107,450
  entries with transliteration, grammar, etymology, Dravidian cognates
  and numbered senses; `nabu define kōṇ` finds an entry by its
  transliteration. The copy keeps one entry per spelling, so homographs
  of the printed Lexicon are missing (CC BY-NC-ND).
- *Middle Dutch.* The deeds of the Antwerp aldermen from 1300 to 1357,
  469 of them, each dated to the day, read from the parchment by
  handwriting recognition (CC BY 4.0); and every manuscript and early
  print of the Dietsche Catoen and Karel ende Elegast, 28,643 verses
  cited by the editors' common verse number, with samples of Maerlant's
  Rijmbijbel (CC BY-SA).
- *Reconstructions.* Twenty-nine more of Wiktionary's reconstructed
  vocabularies, 1,503 entries: Proto-Indo-Aryan, Proto-Anatolian,
  Proto-Nuristani, the Scythian branches, Proto-Mordvinic, Proto-Mari,
  Proto-Mansi, Proto-Selkup, the Austronesian sub-groups and others.

**A query by word pattern.** `nabu search --tokens '[lemma="…" &
pos="NOUN" & case="dat"] [pos="VERB"]' --lang got` finds up to six
adjacent words within a sentence by form, lemma, part of speech and
morphological features, wherever a treebank annotates them. It counts,
scans by book, and has a mode on the Search screen.

**How each text was made.** Every source now says whether its text is an
edition, a transcription, corrected or uncorrected machine reading, or a
machine translation. A hit carries the label when the text is not an
edition, and `search` and `concord` take `--quality` and `--min-quality`
to leave uncorrected readings out.

**Restored readings shown as restored.** The Ugaritic corpus, the papyri
and the EpiDoc inscription sources print what an editor restored in
square brackets and what a scribe omitted in angle brackets, as the
editions do. A line in Ugaritic, Phoenician or the South Arabian
alphabets is searched with its consonants as typed: ḫlm no longer
answers for hlm and ḥlm, and `--fold` brings the wider match back. Both
came from a reader who compared the Ugaritic corpus with its edition
token by token.

**Counting by century.** A word's count by century no longer places a
document dated across several centuries, or a collection of fragments
filed under its author, in its earliest century; such documents are
counted in a closing row, "not placed in a century".

**Nabu Server** has sixteen screens: statistics (collocates, keywords,
frequency lists, counts by century), sign-by-sign reading of cuneiform,
a text's vocabulary and saved result sets join the twelve, and Holdings
lists the kinds of text held. A test now holds the screens level with the command line.
The [Nabu Server page]({{ '/server/' | relative_url }}) walks through
each. The assistant tools number 24, with word lists, person cards and
kinds of document new.

**A library rebuilt.** The whole library was derived again from its
sources and checked: every held passage is searchable, and the 358
reader tasks the project keeps, each with an answer fixed from an
edition or a standard dictionary, all pass on it. A rebuild now restores
the machine-made lemmas of Latin, Syriac and Tibetan itself.

**Mended.** A count now keeps apart the consonants a search keeps apart.
The assistant's search fills its page after leaving restricted texts
out. Two copies of one edition answer once, with a note naming the
other. The Buddhist parallel corpus shows the titles of its Taishō and
Tōhoku texts in place of file names. A dictionary citation of Gellius
opens its chapter, and one of Josephus in Whiston's numbering is left
unresolved, not sent to the wrong section.

**Fetching.** Every fetch reads the host's robots file first and refuses
a path it closes to all programs; the repository and download hosts that
exist to serve deposited files are declared one by one, each with its
reason. The sources read from Wikimedia's sites wait for a route by its
dumps and are not refreshed meanwhile.
