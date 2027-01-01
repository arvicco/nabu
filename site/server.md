---
title: Server
permalink: /server/
description: >-
  Read your Nabu library in your web browser: one command opens pages for
  search, reading a passage, the dictionaries, the sign cards, the
  concordance, a word's descent, a lemma's attestation over time and a
  verse across its witnesses, a text's vocabulary and your saved result
  sets, served from your own computer; the library itself is never changed.
---

Nabu Server is the way into your library for readers who would rather
not use the command line. You type one command once; after that
everything happens in your web browser: searching, reading a passage with
its translation and citation, looking a word up in the dictionaries, a
sign card, a concordance. The pages are served by the Nabu program on
your own computer. They are not a website on the internet, and the
library you read is the one you installed
([Quickstart]({{ '/quickstart/' | relative_url }})).

## Start it

In the Nabu folder:

<p class="command-line">Command: <code class="command">bin/nabu server</code></p>

It prints two lines, the first naming its version and the address, and
opens the address in your browser:

```
Nabu Server <version> — http://127.0.0.1:8790/
Reads the library; writes only the result sets you save. Stop it with Ctrl-C.
```

Leave the command running while you read, and press **Ctrl-C** in its
window to stop it. If port 8790 is in use, the server takes a free one
and prints that address instead. `--port 9000` asks for a port of your
choosing; `--no-browser` prints the address without opening it.

Three things hold on every page:

- **It serves this computer only.** The address `127.0.0.1` is the
  computer's name for itself; no other machine can open these pages.
- **It does not change the library.** Nothing on the pages changes the
  library; growing and updating it stays on the command line. The one
  thing a page writes is a result set you save (*Saved sets* below), and
  it goes to your own folder, as a set saved in a terminal does.
- **Restricted-licence texts are never shown.** Texts the library holds
  for private research, or under terms that forbid passing them on, are
  withheld from the pages entirely, as they are from an AI assistant.
  Every other text carries its licence beside it.

## The one box

At the top of every screen, beside the name, is one box that takes
whatever you type and opens the screen that answers it. Under the bar,
that screen then carries one line saying what the box took your input
for, with the other readings as links: type μῆνις and the Dictionary
opens, with the line *Took μῆνις as a word the dictionaries hold. Also:
as a search · as a lemma*.

The box decides in this order, and the first that holds wins:

1. an address the library holds (`urn:nabu:sblgnt:matt:19.28`) opens it
   in **Read**;
2. a code point (`U+1202D`) or a single character that is not a plain
   Latin letter or digit (`𒀭`, `水`, `𐤀`) opens its card in **Signs**;
3. a reconstructed form with its star (`*bʰer-`) opens its **Descent**;
4. a sign name or code (`AN`, `|ŠEŠ.AB|`, `G5`) opens it in **Signs**;
5. a source's short name (`sblgnt`) opens its card under **Holdings**;
6. a language's name (`Gothic`, `Old English`) or code (`grc`) opens its
   card under **Languages** — unless a dictionary holds the very word as
   typed (`got` is a word of Old Norse): then the word wins and the
   language is offered;
7. a reference — a title or book and a number — that one text holds
   (`Beowulf 1`) opens it in **Read**; one held in several witnesses of
   a work (`MATT 19:28`) opens **Witnesses**;
8. the exact title of one held text opens it in **Read**;
9. a place the gazetteer knows, typed with a capital (`Oxyrhynchus`),
   opens its card under **Places** — unless a dictionary spells the very
   word so as an ordinary word (`Rome`): then the word wins and the place
   is offered;
10. one word a dictionary holds opens the **Dictionary**;
11. anything else — a word no dictionary holds, a phrase — goes to
    **Search**, with any title a near spelling finds (`Ilaid` → Iliad)
    offered.

Beside the screen it opens, a word is offered as a search, as a
dictionary headword, as a lemma of the lemmatized texts and with its
descent — each only where that would answer. The box never guesses in
silence: `Iliad 1.1`, held in Greek and in two English translations,
opens none of them; the box's own page lists each, with the screen it
opens. The decision is made by the Nabu program, the same one an AI
assistant reads, and every lookup it makes is a quick one: it answers at
once. In a terminal, the first line of
`nabu clarify μῆνις` gives the same decision and the command for each
reading.

![The one box: μῆνις typed in the box at the top, and the Dictionary it opened, with the line "Took μῆνις as a word the dictionaries hold. Also: as a search · as a lemma" above the form, the command that gives the same answer in a terminal, the count of 11 entries in 7 dictionaries in Ancient Greek and Koine Greek, and the first sense, wrath, anger, from LSJ, the Middle Liddell and Wiktionary]({{ '/assets/img/server/box.png' | relative_url }})

## The screens

The bar at the top names the screens. The address in the browser
changes as you go, so a search or a passage can be bookmarked.

### Search

Words, a phrase in double quotes, or the start of a word with `*`, across
every text held. Accents are optional (μηνιν finds μῆνιν). Narrow by
language, source, years or one century, place, kind of text and the part
of the library (the core, the default; the printed books of 1500–1800;
or everything held), and the quality of the text (any text; edited only;
edited or hand-transcribed; everything but uncorrected OCR); each hit
names its work, date, source and licence, a hit whose text is not edited
its text quality too (`raw-ocr`, `transcribed` and the like), and opens
in Read. Every word given must be in the passage; a hit names
the words that stand beyond the lines it shows.

Beside the box, choose *the words* or *every form of a lemma* (pietas
finds pietatis and pietate in the annotated texts), and *the passages*,
*how many* (every match counted) or *how many, by century*: the dated
documents holding the words, century by century, and for one word the
rate per million words of each century, drawn as a bar, closed by the
row of documents placed in no century. A click on a
hit's language, date, kind or place keeps only the hits that share it;
the small arrow beside the language and the place opens its card.

![The Search screen: a phrase search for "arma virumque cano" in the Perseus Latin texts, the choices of the words or a lemma and of the passages or a count beside the box, the filters by language, source, years, century, place, kind and part of the library under it, the command that gives the same answer in a terminal, then the four matches, the words found highlighted — the Aeneid's first line leading, then Quintilian (in Latin and in English) and Seneca quoting it — each with its language, date, kind of text, licence and source, and the count above them naming the part of the library searched]({{ '/assets/img/server/search.png' | relative_url }})

![The Search screen with the Text choice set to edited or hand-transcribed: kyrie eleison in Latin, the command nabu search 'kyrie eleison' --lang lat --quality edited,transcribed under the form, then the hits — Dominicus Tinus' account of a Venetian election from the ALIM archive, an edited text with no quality label, then the Kyrie chants of GregoBase, each carrying the label transcribed beside its licence]({{ '/assets/img/server/search-quality.png' | relative_url }})

![The Search screen asking a word pattern: [pos="ADP"] [case="dat" & number="pl"] in Gothic, the choice set to a word pattern, the command nabu search --tokens with the pattern and --lang got, then the matches in passage order from the Gothic Bible — in himinam, "in the heavens", marked in its line — each with its reference (MATT 5.16, MATT 5.45, MATT 5.48, MATT 6.1) and the lemma, part of speech and morphology of each matched word]({{ '/assets/img/server/search-pattern.png' | relative_url }})

![The Search screen counting by century: Latin pietas with the choice how many, by century, the command that gives the same table in a terminal, nabu vocab pietas --by-century --lang lat, under the form, 2,368 dated documents holding it, then the table from the 3rd century BCE to the 21st century CE — documents, matching words and the rate per million words for each century, with a bar beside each — and the line saying how the rate is counted]({{ '/assets/img/server/search-by-century.png' | relative_url }})

### Read

A passage with the lines around it, and beside it what the library knows
about it: what it is, when it was written, its language, where it came
from, its licence, and a ready citation with a **Copy citation** button.
A button below the text names what it will set beside it — *English
translation beside it* on an original, *Classical Tibetan original beside
it* on a translation — and a work held in more languages offers each of
them. The passage is shown beside its own counterpart: where a
translation marks the pages of the original (84000's English marks the
Degé folios), the folio or folios it falls in, named under the text.
Where two texts are paired only as whole works, the page says so and
opens the other side at the same point of the way through, marked as
approximate. A parallel another source states is offered by its own
name — *Classical Tibetan parallel beside it* on the Pāli first sermon,
where SuttaCentral names Toh 337 of the Degé Kangyur as its parallel —
and the page says plainly that it is a parallel, not a translation, and
who states it; the other text is shown at the place that source gives
(folio lines 275a.6–277a.4), or whole where it gives none, and no
sentence is paired with a sentence. *The whole document* opens all of
the text.

A translation names its translator, and where the library holds the
same work translated by someone else in the same language, the page
names them too and links their version of the same line — beside
Butler's English of the opening of the Iliad, Murray's. The list of
other copies of the work names each translator as well.

A second panel beside the passage, **Parallels and links**, gathers
what points to and from it, each kind under its own heading with its
count, each item with its label strip and a link that opens it in Read:

- **Sharing its wording** — the passages held elsewhere that share four
  words in a row with this one: those written earlier first, marked
  (beside Matthew 4.4, the Septuagint's Deuteronomy 8.3 and Philo), then
  those of the passage's own date, marked "of the same date" (Luke and
  Mark beside Matthew), then the later texts, each tier closest first.
  Under a text, **Also in this text** links its other places that share
  the wording — beside Matthew 19.28, Luke 22.30 under Luke 18.29.
  A passage of up to forty words is compared at once; a longer one waits
  for the **Look for passages sharing its wording** button. A long
  passage is compared on its rarest runs of four words first and answers
  within about ten seconds; when it could compare only part, the panel
  says how much. The other screens keep answering while it looks.
- **Links** — what the library's link-mining runs recorded:
  cross-references, text reuse, shared formulas, cognate lines and the
  other kinds.
- **Cited in dictionaries** — the dictionary entries whose citations
  point at this line, with the citation as the dictionary prints it.

An empty group says why: no other passage shares the wording, the
passage is too short to compare, or no link-mining run has read this
source yet — in which case an empty list proves nothing.

![The Read screen: the opening lines of the Aeneid, the first line marked, the command that gives the same passage in a terminal above it, the buttons "Later lines", "English beside it" and "The whole document" below it, and the date, language, upstream, licence and citation in a panel on the right]({{ '/assets/img/server/read.png' | relative_url }})

![The Read screen on Matthew 4.4 in the Perseus Greek New Testament, the verse marked among the lines around it, and on the right, under the list of other copies of the work, the Parallels and links panel after the comparison: ten passages sharing its wording, Deuteronomy 8.3 in the Septuagint first, then Philo's De congressu eruditionis gratia and the patristic commentaries on Luke, each with its language, date, kind of text and licence, "written earlier" where it was, and the shared words beneath it]({{ '/assets/img/server/parallels.png' | relative_url }})

### Dictionary

A word in every dictionary the library holds, grouped. Your word comes
first; then each similar word the lookup also reached (a Sanskrit form
read as the dictionary word it belongs to: *arhat* reaches *arha*,
*arhant* and *arh*), each named with the reason it was reached; a
Sanskrit form reaches Sanskrit dictionaries only. Inside a word the
languages follow, labelled in the label strip's colours. A lookup
narrowed to one language also reads the dictionaries of the language
it descends from and of the languages descended from it, each marked
with whose dictionaries they are and set after the language asked for.
Inside a language, rows that say the
same thing are one row with the dictionaries that give it ("every month
— 3 oracc dictionaries"); every row names the headword it matched in its
own script, and an entry with no short gloss shows its opening words.
"Read the entries" under a language opens each of its entries in full,
and "Only this language" narrows the lookup to that language. Every
citation in an entry that the library holds is a link that opens the
passage in Read. An entry whose dictionary numbers its senses (LSJ,
Lewis & Short) also lists those passages sense by sense, in the
dictionary's order: each numbered sense with its opening words, how many
citations the dictionary makes under it and how many of them the library
holds, the earliest of those with its date, and under it its first
passages, oldest first, each with its date and a few words of its text
round the word — the attestations of one sense of a word. A line under
the senses gives the entry's coverage: the citations it makes, how many
were found in the library, and why the rest were not (the work is not
held, the reference could not be read, or the held edition lacks the
place). A dictionary that attaches its citations to no sense lists them
once, under the entry, and says so.

![The Dictionary screen: the Latin word flamma looked up, the command that gives the same answer in a terminal under the form, then the word in five languages — Latin (a flame, a blazing fire, a Roman surname, from Lewis & Short, Georges and two dictionaries of the LEME collection), Old High German, Old Dutch, Swedish and English — each sense naming the dictionaries that give it]({{ '/assets/img/server/dictionary.png' | relative_url }})

![An entry opened under "Read the entries" on the Dictionary screen: μῆνις in Liddell–Scott–Jones, its citations that the library holds made links, then its passages sense by sense — sense A, wrath, with 22 citations of which 17 are in the library, the earliest Iliad 5.34, and its first five passages oldest first (Iliad 5.34 and 1.1, Hesiod's Shield 21, Pindar's Pythian 4.159, Aeschylus' Agamemnon 701), each with its date and the word marked in its line — the entry's coverage line and its licence]({{ '/assets/img/server/dictionary-senses.png' | relative_url }})

### Signs

The card of a cuneiform sign, an Egyptian hieroglyph or a Han character,
typed as the sign, its name or a catalogue code, with the code point and
catalogue codes printed beside the glyph — or typed as a Han reading
(pinyin with or without the tone, a Japanese on or kun reading), which
lists every Han character read so, a page at a time, the characters the
library's texts carry most first, with each tone as a filter. A choice
beside the box says what the input is: any, a cuneiform value, a sign
name or list number, a hieroglyph (Gardiner code), a Han character, a
Han reading, the glyph's identity, or a Unicode code point or name. With "any", every reading that
answers is shown as its own section, counted: "qi" opens both the
cuneiform sign KIN (qi is one of its values) and the Han characters read
qi (七, 氣, 其 …), and each section offers to show only itself. The choice
is kept in the address, so an answer can be bookmarked or linked.
Signs are also searched: by component (every Han character, cuneiform
compound or hieroglyph containing 氵 and 青, or AN, or N35), by sense
(every sign whose gloss says "water", in cuneiform, hieroglyphs and Han
alike) and by the Han readings in Cantonese, Korean, Vietnamese, Middle
and Old Chinese; each search answers one list, counted and grouped by
script, every sign a link to its own card.
Every other character Unicode encodes, Phoenician 𐤀, Georgian ა, runic
ᚠ, Ogham ᚁ, Linear B 𐀀 and the rest, gets its Unicode card: name,
category, script, block, the Unicode version that encoded it, the code
charts' notes, its direction where it is written right to left, its
related letters (case pairs and the same letter's other forms, each a
link) and how many passages in the library carry it, by language. It can
also be typed as a code point (U+10900) or a Unicode name or a word of
one (PHOENICIAN LETTER ALF, fehu); a word that names several signs lists
them to choose from. Where English Wiktionary has a Translingual entry
for the sign, the card adds it, with the letter's names, value and
descent where the entry states them (ᚠ: the reconstructed name fehu
"cattle", /f/, probably from the Etruscan 𐌅 and the Phoenician waw);
an Ogham card links In Lebor Ogaim, the medieval Irish treatise on the
ogham letters, and a runic card the Old English Rune Poem, opened at the
rune's own stanza — and, for a rune of the younger futhark, the Norwegian
and Icelandic Rune Poems, each with the rune's stanza and Bruce Dickins'
translation of it. Where a sign list the library holds has the sign, the
card shows what the list says, and a sources line names the list each
fact comes from: a Linear A card gives the sign's number in SigLA's list,
its value and logogram name, its Linear B counterpart and how often
SigLA's corpus attests it (a number such as A301 or AB08 opens the card);
an Old Italic letter gives its name, sound and place in the alphabet as
the Raetic and Lepontic wikis of Vienna file it. Where the Unicode name states a sign's number, sound
value or traditional name (Linear B 𐀀 B008, a; Ugaritic alpa; runic fehu;
an Old Turkic letter's vowel class; an Anatolian hieroglyph's Laroche
number and logogram name), the card shows it as a field with its source.
A Han card gives Unihan's English definition of the character ("water,
liquid, lotion, juice" for 水) and its dictionary keys from Unihan: its
place in the Kangxi zidian, the Hanyu Da Zidian, Morohashi, the Guangyun
and Karlgren's Grammata Serica, its phonetic series, Cangjie and
four-corner codes and Cantonese readings; typed with the dictionary's name
("Morohashi 14913", "GSR 535"), a key opens the character's card or lists
every character that shares it. Something that is not a sign gets a plain "no sign
is held" answer; a mistyped name gets the nearest names. Where your computer lacks a font for a sign, a box shows
beside the codes; the screen names the fonts that help (Noto Sans
Egyptian Hieroglyphs, Noto Sans Cuneiform, Segoe UI Historic).

![The Signs screen: "qi" typed with the choice left at any, the command that gives the same answer in a terminal under the form, and the answer in two ways — the cuneiform sign KIN opened, with its code point, sign lists, values, meanings, senses and the licences of its sources, and the 454 Han characters read qi folded beneath it]({{ '/assets/img/server/signs.png' | relative_url }})

![The Signs screen searching by sense: "star" typed with the choice set to Sense, the command that gives the same answer in a terminal under the form, the count of 85 signs by script, then the list grouped by script — two cuneiform signs (3×AN "star, constellation" and GU₂×NUN "evening star"), eight Egyptian hieroglyphs, the newest of them shown as boxes where the computer has no font for them, and the Han characters, 星 first, each with its code point and the gloss that matched]({{ '/assets/img/server/sign-search.png' | relative_url }})


### Concordance

Every line holding a word, the word in its own column with its
neighbours either side. Match the spelling you type, or every form of a
dictionary word. The matches are counted by language, century and
source above the lines; order them by the word before or after; page
through them; save the shown lines as a file with each line's address,
date, source and licence. The filters are the Search screen's, for a
word and a lemma alike — language, source, years, century, place, kind
of text, part of the library and quality of the text — and a click on a line's language,
date, kind or place label narrows the lines to it.

The **Language** box (here and on Search) takes a language code such as
`lat`, or a language with its stage such as `lat:med` for Medieval
Latin: the lines are then those of that stage only, and the count above
them names it ("Language: Medieval Latin"). A stage the library's
language registry does not know is refused with the stages it does know.
Quotes of any kind around a word change nothing. A match whose word
cannot be shown in its line is listed apart with a link to read it
whole, never drawn as a line, and a sentence says how many matches the
page leaves out because their licence keeps them to private research.

![The Concordance screen: Latin eleison in the 20th century with the Text choice set to edited or hand-transcribed, the filters by language, source, years, century, place, kind, part of the library, quality of the text and order under the form, the command nabu concord eleison --lang lat --quality edited,transcribed --century 20, the 103 matches counted by language, century and source — gregobase, openmgh, cantus — then the lines, the keyword in a column of its own and each line's labels beneath it, the GregoBase chants carrying the label transcribed]({{ '/assets/img/server/concordance.png' | relative_url }})

### Descent

A word's line of descent, drawn as a tree from the reconstructed root
down to the word: Proto-Indo-European \*ph₂tḗr, Proto-Germanic \*fadēr,
Proto-West Germanic \*fader, Old English fæder, Middle English fader,
English father. Each step is drawn only where a dictionary the library
holds states it, and names that dictionary; inherited steps are solid,
borrowings dashed with an arrow from the giving word (Latin vinum ⇢
Proto-Germanic \*wīną, on the way to English wine), reconstructed forms
starred in dashed boxes. The strip on the left gives each language's
dates from the language registry, never the date of the word. The
nearest related words sit beside each step, five at a time, with
*+N more* to open the rest; each word opens in the Dictionary, each
passage count in the Concordance. The same content follows as a plain
list. A word looked up on the Dictionary screen has a *Descent* link.

A single letter typed into the form (𐤀, A, ᚠ) draws the letter's descent
across scripts with the same drawing: the chain up to the earliest letter
the held character entries of English Wiktionary name, Translingual and
language sections alike (𓃾, Phoenician
𐤀, Greek Α, Old Italic 𐌀 for the Latin A), and the letters derived from
it, each box opening the letter's sign card. The strip on the left names
each letter's script and code point. Every step is what the cited entry
says — its Descendants list or the wording of its etymology — not a
ruling; a step the entry hedges ("Possibly from …") is drawn faint. A
table under the drawing lists every step with the entry that states it.
A sign card whose Translingual entry tells the letter's descent has a
*Descent across scripts* link; *Draw the word instead* reads the same
input as a word.

![The Descent screen: English father drawn as a tree, the command that gives the same answer in a terminal under the form, a legend of the line styles, then the line Proto-Indo-European \*ph₂tḗr, Proto-Germanic \*fadēr, Proto-West Germanic \*fader, Old English fæder, Middle English fader, English father down the left, each step's related words beside it with their passage counts, and each language's registry dates in the strip on the left]({{ '/assets/img/server/descent.png' | relative_url }})

![The Descent screen on a letter: Phoenician 𐤀 drawn across scripts, the command that gives the same answer in a terminal, the count of 80 letters in the descent, the legend, then the drawing — the Egyptian hieroglyph above, the Phoenician aleph marked as the letter asked, and beneath it Greek alpha, Glagolitic, Imperial Aramaic and Nabataean aleph — and the first rows of the table naming the entry that states each step]({{ '/assets/img/server/letter-descent.png' | relative_url }})

### Witnesses

One reference of a work the library holds in several witnesses, as a
synopsis table: a verse of the New Testament (`MARK 4.14`) in Greek,
Latin, Gothic, Old Church Slavonic, Old English and the rest, a psalm in
its two numberings (`PSA 22.1`), a stanza of the Avesta, a poem of the
Kokinshū (`KOKIN 2`), or a whole chapter (`JON 1`). Each witness that
has the reference is one row: its name, its label strip (the language by
name, the date of the text where it is known, the licence) and its text,
each sentence linked to its place in Read. At Mark 4.14 the rows read ὁ
σπείρων τὸν λόγον σπείρει, qui seminat verbum seminat, sa saijands waurd
saijiþ, сѣѩи слово сѣатъ, Se þe sæwð, word he sæwð. The witnesses with
nothing at the reference — most of the New Testament's papyri and
manuscripts at any one verse — are counted in a sentence, never listed.

Under the table, **the verse's cognates**: words of different witnesses
that descend from one reconstructed root, as the etymological
dictionaries the library holds give it — Gothic waurd, Old English word
and Latin verbum under Proto-Indo-European \*werdʰom — each word with
its language, the forms the text writes and a mark where the dictionary
calls it a borrowing. Last, **how each witness renders a word**: give a
word of the first witness (Greek λόγος) and every other witness's words
in the same verses across the whole work are ranked by how closely their
verses match — Gothic waurd, Old Church Slavonic слово, Latin verbum and
sermo — each with the verses it shares and a link to its passages in
the Concordance.

Every card on these screens, and every concordance line, carries a
strip of labels: the text's language or language stage named in words
("Classical Latin", "Old Babylonian Akkadian"), coloured by its branch
of languages, so Latin, Greek and the Germanic languages each have
their own colour and the stages of one language share it; then its
date, kind of text, place and licence, each where the library knows
it. A dashed outline marks a language stage assigned with less than
full certainty.

![The Witnesses screen: MARK 4.14 typed, the command that gives the same answer in a terminal under the form, the count of 27 of 1,086 witnesses that have the verse, and the first fourteen rows of the synopsis table — the Greek New Testament, Jerome's Vulgate, the Gothic Bible, Codex Marianus, the West-Saxon Gospels, the SBL Greek New Testament, the Clementine Vulgate, the World English Bible, two Church Slavonic codices, the Sahidic and Bohairic Coptic and the Elizabeth Bible — each with its language, date and licence and its text of the verse beside a link to Read]({{ '/assets/img/server/witnesses.png' | relative_url }})

### Lemma

A word's page. Type a lemma (its dictionary form) or any form of it and,
if you know it, its language: a form such as Latin *tulit* opens the
lemma it belongs to, *fero*, with a line saying so and naming any other
lemma the same spelling belongs to. The chart shows how often the lemma
is attested in each century, from the first to the last, an empty century
left empty: by default as occurrences per million words of the same
language and century, so that a century the library holds more of never
makes the word look commoner, or, at a click, as the number of passages.
A table under the chart gives the same numbers century by century, with
the undated attestations last, for screen readers and for print; a line
under it says what a century is (the midpoint of the document's date)
and how much of the language's text is dated at all. Then come the
lemma's spellings with the passages that carry each (each opening in the
Concordance; each verified stem's commonest spelling first, so fero
shows ferre, tulit and lata before the other endings of fer-, then the
verified spellings, then those only a lemmatizer proposed), the dictionaries that hold it, each with its headword,
gloss and licence and opening in the Dictionary, and its earliest
attestations: the ten oldest passages by the date of their document,
each with that date and its kind (composition, the object's own date, edition…),
its labels and the word marked in its line, each opening in Read. A
passage whose lemma was assigned by automatic lemmatization is marked
*automatic*: check the reading before citing it as the earliest. A word
looked up on the Dictionary screen has a *Lemma* link.

![The Lemma screen: Latin pietas, the command that gives the same answer in a terminal under the form, 1,881 attesting passages from the 3rd century BCE to the 20th century CE, the chart of occurrences per million words by century with its peak in the 4th and 5th centuries, the table of the same numbers with the verified and automatic passages apart and the undated last, the ten spellings with their passage counts, the eight dictionaries that hold the word with their headwords, glosses and licences, and the first two of the earliest attestations, lines of Plautus' Asinaria marked automatic]({{ '/assets/img/server/lemma.png' | relative_url }})

### Places

A place by its exact name in the gazetteer (*Segesta* works, *Seges*
does not), its Pleiades number (`462281`) or a reference from another
gazetteer (`tm:2788`, `cigs:GIR`). The card gives the place's name, its
gazetteer reference with a link to the gazetteer's own page, the other
references the same place carries, its kind, periods and point, and the
documents found or written there: by source, and century by century in a
small table (each document in the century of its earliest date, the
undated counted apart). Documents placed there in another role — a
letter's sender place, its destination, where it was received — are
counted with their role, on the card and beside the place on Read.
Documents that name the place in their findspot
but carry no gazetteer number are counted on their own line, never added
in. A link opens Search kept to the place: type the words and only the
texts from there are searched. On Read, a passage's findspot opens this
card.

![The Places screen on Lilybaeum: the command that gives the same answer in a terminal, the card with its Pleiades reference and link, its Trismegistos reference, kind, periods, point and credit, the documents recorded there by source, the table of documents century by century from the 4th century BCE to the 6th century CE with the undated counted apart, the link to search the texts found or written there, and the documents that name it in their findspot without a gazetteer number]({{ '/assets/img/server/place.png' | relative_url }})

### People

Every passage that names a person (or a place) by name, counted exactly:
the names an edition marks, every form a lemmatized text gives the name
(Κροῖσος finds Κροίσου and Κροίσῳ), and the listed forms elsewhere.
Another script or language is another name: add it under *Also as*
(Κροῖσος, also *croesus*). The card says what it covers and what it
cannot, the documents naming the person most and the first passages,
each opening in Read, each source opening its card. Beside it come the
person records of that name in the held prosopographies (`nabu person`:
CBDB, EDH, DPRR, PNA, Syriaca.org and the others) — each record's
authority, names, years, dynasty and own fields, and the texts it cites,
a held one opening in Read — then the catalogue's values naming the
person (a ruler, an author, a recipient), each with its sources. Where
the name is an author's, the works the library holds by that author
follow, each with its number of copies.

![The People screen on Κροῖσος: the command that gives the same answer in a terminal, the passages and documents counted, those marked by an edition, found by lemma and by the listed forms, the forms, what the card covers and cannot, the documents naming him most — Herodotus' Histories, then Xenophon's Cyropaedia, a Lexicon and Diodorus' Bibliotheca historica — and the first passages, each with its language, licence, source and how it was found]({{ '/assets/img/server/people.png' | relative_url }})

![The foot of the People card on Plato: the person records of Plato — プラトン · Plato from the Aozora Bunko authors, 427–347 BCE, and Plato in Syriaca.org — then the catalogue's values naming him, Plato [author] in perseus-greek, glaux, diorisis and three sources more, Plato Comicus and Plato. in EEBO-TCP, each with its documents, and the first twenty of the 48 works by Plato held, from Alcibiades 1 to Lovers, each with its number of copies]({{ '/assets/img/server/people-records.png' | relative_url }})

### Languages

The list of every language the library holds text in, with its documents,
verified lemma rows and dictionaries, filtered as you type a name or a
code; a tick adds the languages held only in dictionaries. A language
opens its card: its name and family, its line of descent (Latin ←
Proto-Italic ← Indo-European, each step a link), its note, what the
library holds in it, the dictionaries on its shelf, the documents by
source, and its stages oldest first — each with its dates and the
documents filed under it, an empty stage listed with none — with links
into Search and Dictionary kept to the language, and from each stage into
Search kept to that stage. Every language label on every screen opens the
language's card.

![The Languages screen on Latin: the command that gives the same answer in a terminal, the card with its family, its line of descent — Latin ← Proto-Italic ← Indo-European, each step a link — its research desks and note, the sources that file the code under a stage, what the library holds in Latin and the links into Search and the Dictionary]({{ '/assets/img/server/language.png' | relative_url }})

![The foot of the same card: the table of Latin's stages oldest first, from Old Latin to New Latin, each with its dates and its documents, then the two registers and the documents filed under no stage]({{ '/assets/img/server/language-stages.png' | relative_url }})

### Holdings

Every source the library holds, under the headings of the map of sources
(Greek & Latin, Biblical & Near Eastern, Slavic, …), each with its
documents, passages, dictionary entries, licence and the start of its
description, filtered as you type. A source opens its card: its
description, its counts, its passages by language (each language opening
its card), its dates, licence and dictionaries, a line saying when the
library last read it and what the last check of its upstream found, and
its documents fifty at a time, each opening in Read. A source held for private research is
counted and named, never opened. On Read, the passage's source opens its
card. *The kinds of text the library holds* opens the census of the kind
axis (`nabu kind census`): every class of text — letter, funerary,
legal, literary — with its documents and sources, the largest first; a
class opens the sources holding it, and a search of its texts.

![The Holdings screen on the SBL Greek New Testament: the command that gives the same answer in a terminal, the card with its description, its 27 documents and their passages, its passages by language, its dates and its licence, CC BY 4.0, then its 27 documents, the books from 1 Corinthians to Titus, each with its language and licence and opening in Read]({{ '/assets/img/server/holdings.png' | relative_url }})

![The kinds of text the library holds, opened from Holdings: the command nabu kind census, the documents that carry a kind and those in sources that carry nothing genre-shaped, then every class the largest first — literary, administrative, historiography, funerary, ritual, mark, legal … — each with its documents, its sources and a link to search its texts]({{ '/assets/img/server/kinds.png' | relative_url }})

![One kind opened: letter, the command nabu kind census --class letter, 54,788 documents in 74 sources with the link to search its texts, then the sources holding letters, the largest first — cdli, papyri-ddbdp, oracc, pceec2, pgp-geniza, ibsen-skrifter … — each with its documents and opening its card]({{ '/assets/img/server/kind-class.png' | relative_url }})

### Statistics

Four counts over the library, one at a time, chosen by the links at the
top of the screen; each table carries the numbers the command prints.

- **Collocates.** The lemmas found with a lemma more often than their
  own frequency would lead you to expect, ranked by logDice: together
  means in the same passage, a passage of more than 80 lemmas (a chapter,
  a page) left out. Each collocate opens the passages that hold
  both, each passage with its labels and opening in Read. Tick *Word
  forms*, or give a window, a source or dates, to count the words of the
  text standing within a few words of it instead, scored by logDice,
  log-likelihood or mutual information; a large language is read through
  an even sample, and the page says how much was read and which totals
  are estimated (marked ≈).
- **Keywords.** The words commoner in one part of the library (A: a
  language, a century, a source) than in another (B), with their counts
  on each side, G² (how sure the difference is) and the log ratio (how
  big it is), and every rule the list was read by — or one set of
  documents against another, by their addresses.
- **Frequency list.** The commonest words, or with *Lemmas* the
  commonest dictionary forms, of a language, a source or one document,
  each with its count and its rate per million. A word opens a search, a
  lemma its Lemma page.
- **By century.** How many dated documents hold a word in each century
  and, for one word or one prefix (στρατηγ*), the words counted and their
  rate per million words of that century in the same language; a link
  opens the lines in the Concordance. A document counts in the century
  of its earliest date. One dated over more than two centuries, a
  fragment collection or doubtful work dated only by its author's era,
  or a document whose date belongs to another text on the same stone is
  counted in no century: the last row, *not placed in a century*, holds
  them, words and rate included, and the total counts them.

An index not built yet in your library is said in a plain line, never
an empty table. A text's own vocabulary profile against the library
(`nabu vocab URN`) and the dated library by century are on the
Vocabulary screen.

![The Statistics screen on the collocates of Latin hostis: the four panel links, the form with its language, word forms, window, measure, source, dates, tier and floor, the command that gives the same answer in a terminal, the count of 6,375 passages, what together means, and the table of fifteen collocates — miles, castra, proelium, exercitus, acies … — with the passages they share, their own passages and their logDice]({{ '/assets/img/server/statistics.png' | relative_url }})

![The Keywords panel: Latin of the 1st century CE against Latin of the 1st century BCE, the command, the counts on each side, the reading rules — compared like for like across three lemmatizing sources, two closed-class words left out — and the twelve keywords, quomodo, animal, ideoque, alioqui … each with its count in A and in B, G² and log ratio]({{ '/assets/img/server/keywords.png' | relative_url }})

![The Frequency list panel: the commonest lemmas of Ancient Greek, ὁ, καί, δέ, εἰμί, αὐτός … each with its count and its rate per million, after the line saying what is counted]({{ '/assets/img/server/frequency.png' | relative_url }})

![The By century panel on στρατηγ* in Ancient Greek: the command nabu vocab 'στρατηγ*' --by-century --lang grc, 5,999 dated documents and a link to the lines in the Concordance, the table century by century from the 6th century BCE to the 21st century CE, each with its documents, the words counted and their rate per million, closed by the row not placed in a century — 539 documents, 2,411 words — and the notes saying how a document is placed and why some are placed in none]({{ '/assets/img/server/by-century.png' | relative_url }})

### Sign by sign

Cuneiform transliteration read through the Oracc Sign List, token by
token: type lines of transliteration as the corpora spell it
(`lugal-e {d}en-lil2-ra`; `sz` for š, a digit for the index) or give the
address of a tablet or a line of the cuneiform corpora. Each token shows
its sign drawn from its code point, the value as read, the sign's name —
which opens the sign's card on the Signs screen — and one plain status:
one sign, the sign named, one of several signs (all of them listed), a
sign not in Unicode, broken, or not in the sign list. Determinatives are
marked. A tablet shows its licence; the sign list's own licence is named
under the reading. Transliteration typed into the box at the top is
offered *sign by sign* beside the search.

![The Sign by sign screen on a CDLI tablet: the command that gives the same answer in a terminal, the tablet's address and licence, then its lines — 1(gesz2) 4(disz) 1/2(disz) gurusz u4 1(disz)-sze3 and the next ones — each token a small card with its cuneiform sign, the value, the sign's name as a link and its status, the determinative marked]({{ '/assets/img/server/sign-by-sign.png' | relative_url }})
### Vocabulary

Five answers in five tabs, each list saved as a file with one button:

- **A text's words** — the address of a document, a passage or a range
  of one (`bin/nabu vocab`): how many of its words carry a lemma, its
  distinct lemmas, its most distinctive lemmas (used there far more than
  in the rest of the library: Caesar's Gallic War leads with the Aedui,
  the Helvetii and Caesar), each opening the Lemma screen, and the lemmas
  it uses only once. A text whose words carry no lemma says so and names
  the languages that have them; a text lemmatized by a lemma layer
  counts by passage, and says so.
- **By century** — the dated library century by century
  (`bin/nabu vocab --by-century`): with the box empty, how many dated
  documents each century holds; with a word or a prefix (`στρατηγ*`),
  how many of them hold it, with the rate per million words for one word
  or one prefix. It narrows by language, licence class, years, century,
  place and part of the library.
- **Word senses** — the passages whose words are annotated with a
  numbered word sense, as the Digital Corpus of Sanskrit's are
  (`bin/nabu sense`): by the sense's number or its name (finger), or a
  word inside its gloss, each passage with its annotated words.
- **Formulas** — the runs of words a tradition repeats
  (`bin/nabu formulas`): in one source, or in the works whose address
  begins with what you type (`urn:cts:greekLit:tlg0012`, Homer), each
  with how often it occurs and the first places, each opening in Read.
  The page mines up to 300,000 passages at once; for a larger source it
  says so and gives the command that mines it.
- **Your notes** — the notes you wrote with `bin/nabu note`, oldest
  first, each opening what it is written on.

![The Vocabulary screen on Caesar's Gallic War: the command that gives the same answer in a terminal, the counts of its words with a lemma, its distinct lemmas and those it uses once, then the table of the most distinctive lemmas — the Aedui, the Helvetii, Caesar, Gallia, Ariovistus — each with its count in the text and in the library]({{ '/assets/img/server/vocabulary.png' | relative_url }})

![The By century tab on the Vocabulary screen: στρατηγ* in Ancient Greek, the filters by language, licence class, years, century, place and part of the library, the command nabu vocab 'στρατηγ*' --by-century --lang grc, 5,999 dated documents holding it, and the table from the 6th century BCE to the 21st century CE with the documents, the words and the rate per million words of each century, a bar beside each]({{ '/assets/img/server/vocab-by-century.png' | relative_url }})

![The same tab with the box empty: the dated library itself, the command nabu vocab --by-century, 3,043,017 dated documents in the core library, and the table of dated documents century by century from the 35th century BCE, a bar beside each]({{ '/assets/img/server/vocab-dated.png' | relative_url }})

![The Formulas tab on Homer: urn:cts:greekLit:tlg0012 in Greek, 27,800 passages read, and the table of the word runs repeated most — ὡς ἔφατ', οἱ δ', τὸν δ' αὖτε προσέειπε, τὸν δ' ἀπαμειβόμενος προσέφη — each with how often it occurs and its first places in the Iliad and the Odyssey]({{ '/assets/img/server/formulas.png' | relative_url }})

![The Word senses tab on "finger": the command nabu sense finger, the two senses of the Digital Corpus of Sanskrit's sense list named finger, the length of a finger as a measure and the member of the hand, and the first passages annotated with either, each with its annotated word]({{ '/assets/img/server/senses.png' | relative_url }})

### Saved sets

A result set keeps a search, a concordance or a lemma's passages as they
were: the question, the library state it ran on, the total and every
address (`--save NAME` in a terminal). Under the command on Search,
Concordance and Lemma a box saves what that command prints under a name
you give; the server runs the command with `--save` itself, so the set is
the same as one saved in a terminal, and it is kept in your own folder
(`local/saved-sets/`), which a rebuild never touches. A name already used
is replaced, after the page asks.

The Saved sets screen lists them (`bin/nabu rerun --list`), each with its
command, its total, the library state it ran on and the line to cite it.
**Run again** runs it on today's library and shows what changed — the
library states, the totals, the addresses added and gone
(`bin/nabu rerun NAME`); **Open on its screen** asks the same question on
Search, Concordance or Lemma. A server opened to other machines
(`--open-to-network`) lists the sets but neither saves nor runs them.

![The Saved sets screen: two sets — gallia, a phrase search with 1 hit, and pietas, a concordance of the Latin lemma pietas with 1,796 matching passages — each with its command, the library state it ran on, the line to cite it, a Run again button and a link to open it on its screen]({{ '/assets/img/server/saved-sets.png' | relative_url }})

![The box under the command on the Concordance screen: the concordance of the lemma pietas in Latin, the command nabu concord --lemma pietas --lang lat --limit 25, and beneath it "Keep these results as a set:" with a field for the name and a Save as a set button]({{ '/assets/img/server/save-set.png' | relative_url }})

## From the page to the command line

The pages also teach the command line. Under the form of every screen,
as soon as an answer is drawn, a box headed *The same from the command
line* shows the `nabu` command that gives the same answer in a terminal,
with a **Copy** button and a *How to run this* link to the
[Quickstart]({{ '/quickstart/' | relative_url }}). Every field of the
form is there as the command's own option, quoted the way a shell needs
it — a phrase in double quotes inside single quotes, Greek, Hebrew or
cuneiform as typed:

```
nabu search '"Tantae molis erat"' --source perseus-latin --limit 3
nabu define ἀρετή --lang grc --limit 10
nabu show urn:cts:greekLit:tlg0012.tlg001.perseus-grc2:1.1 --context 12
nabu concord ἐπιούσιον --source sblgnt --sort right1 --limit 25
```

The line follows the page: *Later lines* in the Concordance, another
order, another reading of a sign, a translation opened beside a passage
(`--parallel`) each give their own command. The command is written
by the same program that answered, from the very request it answered, so
it gives the same texts in the same order.

Where the page does something the command line cannot do yet, the box
says so in a sentence under the command instead of showing one that
gives something else: a Concordance page after the first (the command
prints from the first line), a document cut short on the page (the
command prints every line), a page of a long Han reading list (the
command lists every character at once), a Descent drawing opened
further at one word or started from one chosen entry (the command prints
the line of descent as text), and the first cognate sets of a long list
on the Witnesses screen (the command prints them all).

## Where the answers come from

The pages ask the same read-only tools an AI assistant uses when it is
connected to your library ([Assistant]({{ '/mcp/' | relative_url }})),
inside the same program, so the pages and the assistant answer the same
question the same way. The commands on the [Tools]({{ '/tools/' | relative_url }})
page print the same facts at the command line, and the
[Examples]({{ '/examples/' | relative_url }}) page names, beside each of
its first four answers, the screen that gives it.

The full guide (stopping, ports, fonts, what is not shown and why, and
how to report a fault) is in the repository's manual:
[docs/manual/nabu-server.md]({{ site.repository_url }}/blob/main/docs/manual/nabu-server.md).
A fault is reported as an
[issue]({{ site.repository_url }}/issues) with the address from the
browser's address bar and the version named at the foot of the page.
