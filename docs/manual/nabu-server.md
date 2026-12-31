# Nabu Server — reading the library in your browser

Nabu Server shows your library in your own web browser: you type one
command, and everything after that happens in the browser window. It is
for reading — searching, opening a passage, looking a word up, a sign
card, a concordance — and it changes nothing in the library. The one
thing a page writes is a result set you save (see *Saved sets*), into
your own folder, as `--save` does in a terminal.

You need a Nabu checkout that already holds something (the
[Quickstart](../quickstart.md) takes you there). The pages are served by the
program on your computer; they are not a website on the internet.

## Start it

In the Nabu folder, type:

```
bin/nabu server
```

It prints two lines and opens the address in your browser:

```
Nabu Server <version> — http://127.0.0.1:8790/
Reads the library; writes only the result sets you save. Stop it with Ctrl-C.
```

`127.0.0.1` is the name every computer has for itself: only a browser on
this same computer can open the address. If port 8790 is already in use,
the server says so in one more line and takes any free port instead; the
address it prints is the one to use. Leave the command running while you
read. An address you bookmark keeps working the next time, as long as the
port is the same. While the browser opens, the server opens the library
in the background, so the first screen answers as fast as the ones after
it.

## The one box

Beside the name at the top of every screen is one box that takes
anything: type, press **Go** (or Enter), and the screen that answers
opens. Above that screen's own form, one line says what the box took
the input for, the other readings as links:

```
Took μῆνις as a word the dictionaries hold. Also: as a search · as a lemma
```

An empty box is refused in words under it (*Type a word, a reference, a
sign, a place, a language or a source.*); nothing is asked of the
library.

**How it decides.** The decision is made once, by the program, not by
the page: the page sends the input to `/api/route` (the same read-only
reading an AI assistant gets from the reference reader, under `route`)
and follows the answer — the screen, its arguments, what the input was
taken for, and every other reading that would answer, each with its
command line. The rules are ordered; the first that holds chooses the
screen:

| # | The input | Opens |
|---|---|---|
| 1 | an address the library holds (`urn:nabu:sblgnt:matt:19.28`) | Read |
| 2 | a code point (`U+1202D`) | Signs |
| 3 | one character that is not a plain Latin letter or digit (`𒀭`, `水`) | Signs |
| 4 | a reconstructed form with its star (`*bʰer-`) | Descent |
| 5 | a sign name or code the sign lists hold (`AN`, `\|ŠEŠ.AB\|`, `G5`) | Signs |
| 6 | a source's short name (`sblgnt`) | the source's card (Holdings) |
| 7 | a language name the registry holds (`Gothic`, `Old English`), or a language code (`grc`) that no dictionary holds as a word spelled so | the language's card |
| 8 | a reference one text holds (`Beowulf 1`) | Read |
| 8 | a reference an aligned work's witnesses hold (`MATT 19:28`) | Witnesses |
| 9 | the exact title of one held text (`Beowulf`) | Read |
| 10 | a place the gazetteer knows, typed with a capital, that no dictionary spells so as a word (`Oxyrhynchus`) | the place's card |
| 11 | one word a dictionary holds (`μῆνις`) | Dictionary |
| 12 | anything else: a word no dictionary holds, a phrase | Search |

**What else is offered.** Beside the screen chosen, the line offers each
other reading that would answer: the word *as a search*, *as a dictionary
headword*, *as a lemma* (the lemmatized texts file it), *its descent*
(an etymological dictionary states it as a descendant), *the place*, *the
language*, the held texts of that exact title, and on Search the titles
a near spelling finds (`Ilaid` → *Iliad (a near title)*). A code a
dictionary also holds as a word (`got`, Old Norse "got") opens the
Dictionary and offers *the language Gothic*; a place that is also an
ordinary word (`Rome`) opens the Dictionary and offers *the place*.

**Never a silent guess.** When no one reading can be chosen — `Iliad
1.1` is held in Greek and in two English translations; an address the
library does not hold — the box opens no screen: its own page (`#go?q=…`)
lists every reading, each with the screen it opens, and the command
`nabu clarify` that gives the same list.

**The same in a terminal.** `nabu clarify` prints the decision first:

```
$ bin/nabu clarify μῆνις
clarify "μῆνις"
taken as a word the dictionaries hold → nabu define μῆνις --limit 3
  or as a search → nabu search μῆνις --limit 20
  or as a lemma → nabu lemma μῆνις
…
```

**Its cost.** Every lookup the box makes is one quick indexed read: the
source names, the exact-name index the reference reader keeps (titles,
sources, dictionary headwords, places), the lemma index, the reflex index
under the word's own languages, the alignment index under each work; the
language registry and the sign list are held in memory. It never reads a
whole table, and answers in a fraction of a second.

## The screens

The bar at the top of the page names the screens. Each screen's address
changes as you use it (the part after `#`), so a search or a passage can
be bookmarked or sent to someone who runs Nabu too.

### Search

Words, a phrase in double quotes, or the start of a word followed by `*`,
across every text in the library. Accents and other marks are optional:
`μηνιν` finds μῆνιν. Below the box you can narrow by language (a code such
as `grc` or `lat`), by source, and by years (`From` and `To`; a year before
the common era is negative, `-300`), by one century (`5` the 5th century,
`-2` the 2nd century BCE), by place, by kind of text (`letter`,
`funerary`, `literary/narrative/epic`) and by the part of the library
(*Part*: the core library, the default; the printed books of 1500–1800
alone; or everything held), and by the quality of the text (*Text*: any
text, the default; edited only; edited or hand-transcribed; or everything
but uncorrected OCR). Each hit shows its work, date, source and
licence, and opens in Read; a hit whose text is not edited also shows
its text quality (`transcribed`, `corrected-ocr`, `machine-read`,
`raw-ocr` or `machine-translated`) beside the licence. The count by
century reads every text whatever its quality, and says so when a
*Text* choice was made. Every word you give must be in the passage;
when some of them stand further on than the lines shown, the hit names
them under the lines (*Also in the passage, outside this window*).

Two choices beside the box change what is asked and what is shown:

- *the words*, *every form of a lemma* or *a word pattern*: a lemma finds
  every inflected form in the annotated texts (`pietas` finds *pietatis*,
  *pietate*); a form that is no lemma (`tulit`) names the lemmas it is a
  form of, each a link (`nabu search --lemma`). A word pattern asks the
  annotated texts word by word, one bracket per word —
  `[pos="ADP"] [case="dat" & number="pl"]` is a preposition followed by a
  dative plural — and needs a language or a source; each hit marks the
  matched words and lists their lemma, part of speech and morphology, and
  *how many* counts the matches (`nabu search --tokens`; the notation is in
  [docs/token-query.md](../token-query.md)). It reads the language and the
  source only: the other filters are named on the page as not applied.
- *the passages*, *how many* or *how many, by century*: *how many* counts
  every match under the filters, never a sample (`nabu search --count`);
  *by century* gives, for the words typed, the dated documents that hold
  them century by century and — for one word or a prefix — the matching
  words and their rate per million words of that century, with a bar for
  each (`nabu vocab --by-century`, the command shown under the table).
  Documents counted in no century close the table in a row of their own,
  *not placed in a century*, with a line saying why. It
  takes the language, years, century, place and part of the library; a
  lemma's centuries are on the Lemma screen, which the page links to.

**A click on a label narrows.** On every hit, and on every Concordance
line, the language, date, kind and place labels are links: a click keeps
only the results that share it — the language or language stage, the
century (or the years, when the date spans more than one), the kind of
text, the place — with the other filters kept. The small arrow ↗ beside
the language and the place opens its card on the Languages or Places
screen. A place in another role (a letter's sender's place) is not where
the text was written or found, so it is not a filter.

### Read

One passage with the lines around it (*Earlier lines* and *Later lines*
fetch more), with everything the library knows about it on the right: what
it is, when it was written, its language, where it came from (with a link
to the document upstream where the library has one), its licence, and a
ready citation with a **Copy citation** button. The button below the
text says what it will set beside it, in the language's name: *English
translation beside it* on an original, *Classical Tibetan original beside
it* on 84000's English, *Oscan original beside it* on an ItAnt
translation; a work held in further languages adds one button for each.
It never offers the passage's own language. What is shown is the
passage's own counterpart: a translation that marks the original's pages
(84000's English marks the Degé folios) is shown beside the folio or
folios it falls in, and the grain is named under the pair ("folio 72b",
"paragraphs 7.137–7.141" from the Tibetan side). Where two texts are
paired only as whole works, the page says that the exact counterpart is
not marked and opens the other side at the same proportion of the way
through, marked approximate (a dashed rule beside it). A parallel that
another source states is offered under its own word — *Classical Tibetan
parallel beside it* on the Pāli of SN 56.11, whose parallel in Toh 337
SuttaCentral states — after the passage's translations and editions; the
page says it is a parallel, not a translation of the text, and who states
it, and shows the other text at the place the statement gives (folio
lines 275a.6–277a.4, named under the pair) or whole, said so, where it
gives none; it never pairs a sentence with a sentence. Where several
parallels are stated in one language, the one with a stated place is
shown and the others are named in the note. A language the
pairing cannot serve is answered in words naming the language that can;
*Writing* switches
to vertical writing for scripts written that way; *The whole document*
opens all of it. Any passage address (a URN) can be pasted into the box.

A passage of a translation names its translator under the title. Beside
a translation, the page names whose it is and the other translators of
the same work in the same language, each a link to their version of the
same line where they hold it, else to their whole translation ("This
translation is Samuel Butler's. Also translated by Augustus Taber
Murray."). Under *Other copies of this work* each copy names its
translator where its document states one.

**Parallels and links.** A second panel under the first gathers what
points to and from the passage. Each group is headed with its count;
each item carries the label strip and opens in Read.

- *Sharing its wording*: the passages that share four words in a row
  with this one (`nabu parallels`), the ten closest: those composed
  earlier first, marked "written earlier", then those of the passage's
  own date, marked "of the same date" (Luke and Mark beside Matthew:
  sibling witnesses, never its later reception), then the rest; copies
  held in several sources folded into one line, the shared words under
  each, and "Also in this text:" linking the text's other places that
  share the wording (three shown, the rest counted; Luke 22.30 under
  Luke 18.29 beside Matthew 19.28). A passage of up to
  forty words is compared when the page opens; a longer one waits for
  the *Look for passages sharing its wording* button. Up to 64 runs of
  four words are all looked up; a longer passage has its rarest runs
  looked up first, at most 320, within about four seconds, and the
  rare-word comparison is bounded too, so any passage answers within ten
  seconds (measured on the full library: Matthew 4.4 under half a second,
  a 21-word sentence of Caesar about two, a 180-word paragraph of Cicero
  about eight, against a minute before; Butler's page-long Iliad 1.1
  about five, against ninety). A passage compared only in part says so
  under the list ("compared on its 320 rarest runs of four words out of
  640"). The comparison runs on a tool table of its own, so the other
  screens answer while it looks. Where the passage carries gold lemmas,
  *Sharing its rare words* adds passages that share two or more of its
  rare words.
- *Links*: what the link-mining runs recorded (`nabu links`), one group
  per kind — cross-references, parallels found by a mining run, text
  reuse, shared formulas, cognate lines, translations and the rest —
  eight per kind, with "8 of 23 shown" where there are more. A
  counterpart the library no longer holds is named, not linked.
- *Cited in dictionaries*: the dictionary entries whose citations point
  at this line — the same resolution the Dictionary screen uses for an
  entry's citations, read backwards; a citation of a work counts for the
  line in every edition of its language, never for a translation.

Where a group is empty the panel says why: no other passage shares the
wording; the passage is too short to compare (fewer than four words); no
links are recorded; or no link-mining run has read this source's texts,
so an empty list proves nothing. Links found from the other end on a
source no run has read are shown, and the panel says how they were found.

### Dictionary

A word looked up in every dictionary the library holds, grouped. The
count line says, in words, how many entries and dictionaries matched,
your word's languages, and the similar words. Then:

- **Your word** — the headwords spelled as typed, case and marks aside.
- **Similar words** — each headword a lookup rule also reached, named,
  with the rule: the Sanskrit form table (the annotated texts read
  *arhat* as a form of *arha*, *arhant* and *arh*), the Sanskrit
  stem/nominative rule, the Tibetan verb table, the Latin spelling
  variants. There is no prefix or truncation matching. Each table
  answers for its own language only: the Sanskrit tables reach Sanskrit
  dictionaries, never the same letters in another language.
- Inside each word, its **languages**, labelled and coloured like the
  label strip; one family's languages and a language's stages stand
  together. A lookup narrowed to one language ("Only this language")
  also reads its kin's dictionaries — the language it descends from and
  those descended from it — each marked with a chip naming whose
  dictionaries they are ("from the Gaulish dictionaries — the language
  Transalpine Gaulish descends from"), after the language asked for.
- Inside a language, its **senses**: glosses equal or contained in one
  another (case, marks, punctuation and remarks in parentheses aside)
  are one row listing the dictionaries that give it; a sense bank's
  division (the Digital Corpus of Sanskrit's senses) leads. Every row
  names the headword it matched in its own script, with the Latin
  spelling the shelf files it under where the headword has none. An
  entry with no short gloss shows its opening words, marked "from the
  entry". Four senses show; "Show more" opens the rest.
- **Read the entries** opens the language's entries in full; every
  citation that points at a passage the library holds is a link into
  Read.
- **Passages in the library, sense by sense** — on an entry whose
  dictionary numbers its senses (LSJ, Lewis & Short): each numbered
  sense that holds a passage, and each sense above one, in the
  dictionary's order and indented by depth, with its numeral, its
  opening words and its own passages as links into Read (λόγος
  "computation, reckoning" with Herodotus 3.142; "talk" with Iliad
  15.393). Five passages show under a sense, the rest counted. An entry
  opened in full shows every numbered sense instead, each with the count
  of its citations and of those the library holds, the earliest with its
  date, and its first five passages oldest first, each with its date and
  a snippet with the word marked; a closing line gives the entry's
  coverage, the citations not found counted by reason (work not held,
  reference not read, passage not in the held edition). A dictionary
  that attaches no citation to a sense lists them once under the entry,
  and says so. The terminal's `nabu define WORD --senses` prints the same
  report. **Only this language** narrows the lookup to that language, as
  the language box (optional) does.

### Signs

The card of one sign: a cuneiform sign, an Egyptian hieroglyph or a Han
character, typed as the sign itself, by its name or reading (`AN`), or by
a catalogue code (`S34`, `MZL10`). The card prints the code point and the
catalogue codes beside the glyph.

Every other character Unicode encodes gets its Unicode card, drawn from
the Unicode Character Database: the Unicode name, the category in words
(letter, mark, number with its value…), the script and any other scripts
that use the character, the block, the Unicode version that encoded it,
formal aliases, the decomposition, the code charts' own aliases, notes
and cross-references, the direction where the character is written right
to left, the related signs (case pairs and the same letter's other
encoded forms: Georgian ა, Ა, Ⴀ and ⴀ), and the number of passages in the
library that carry it, by language, with a link into Search. Besides the
glyph, the card is reached by a code point (`U+10900`) or by a Unicode
name, whole or by one of its words (`PHOENICIAN LETTER ALF`, `fehu`); a
word several signs share lists them to choose from (the choice "Unicode
code point or name"; with "Any" a word of a name is tried only when
nothing else answers, so `AN` stays the cuneiform sign).

Under the card, two notes from the library itself. Where English
Wiktionary has a Translingual entry for the sign (the `wiktionary-mul`
shelf), the entry's definition is shown with the letter's names, value
and descent where the definition states them, and the shelf is named
(ᚠ: name \*fehu "cattle", value /ɸ/ or /f/, descent "Probably from the
Etruscan 𐌅 (v), from the Phoenician character waw"). And where the
library holds a text about the sign's writing system, it is linked into
the reader: In Lebor Ogaim (the Ogam Tract, in the Auraicept na n-Éces)
from every Ogham card, the Old English Rune Poem from every runic card
(and the Norwegian and Icelandic Rune Poems from the younger futhark's,
the stanza's text and its translation shown under the link),
opened at the rune's own stanza where the poem has one. The same notes
are printed by `nabu char` and given by the assistants' sign tool.

Below them, what the held sign lists say of the sign, one block per list
and a "Sources:" line naming each list: for a Linear A sign, SigLA's
number, phonetic value, Latin logogram name, variants, composition, the
Linear B sign it shares its number with (shown as that sign) and the
count of its attestations in SigLA's inscriptions; for an Old Italic
letter, the Raetic (`tir-characters`) and Lepontic (`lexlep-characters`)
character pages' name, sound and place in the alphabet, with a link to
the page. A Linear A number (A301, AB08) opens the sign's card; a SigLA
number no Unicode character encodes (A1000) answers with the list's own
entry. The lists are filed by the sign search build (`rake
builders:sign_search`).

Many historic scripts write a sign's number, sound value or traditional
name into its Unicode name, and the card reads them back out under "What
the name tells", each with its source: Linear B's Bennett number, sign
class and value or sense (𐀀 B008, syllabogram, a; 𐂀 B100, ideogram,
man), Linear A's GORILA number and the Linear B sign it shares, the
Cypro-Minoan number, the sound values of the Cypriot syllabary, Old
Persian, Brahmi, Kharoshthi and Meroitic, the letter names of
Phoenician, Ugaritic, Gothic, Ogham, Georgian, Armenian, Coptic,
Glagolitic, Hebrew, Syriac, Aramaic and the other alphabets named that
way (alf, alpa, ahsa, beith), the rune names by tradition with the rune's
value (ᚠ fehu · feoh · fe, f), the Old Turkic variety, consonant and
vowel class (Orkhon b of the front series), the Old Hungarian letter name
and value, and the Anatolian hieroglyph's Laroche number with its
logogram name or syllabic value from the code charts (L. 1, EGO). For
the Ugaritic, Gothic and Phoenician alphabets, whose names give the
letter's name but not its value, the card adds the sound value and the
letter's place in its alphabet from a standard handbook, named beside
the field (𐎀 alpa: ʾa, position 1 of 30 in the abecedary). Where a
name's shape is unclear the card says nothing rather than guess. A
Linear B Bennett number (`B008`, `B100`), a Linear A number of a sign
shared with Linear B (`AB001`) or a Cypro-Minoan number (`CM001`) opens
that sign's card.

The Han card gives the character's English definition as the Unihan
database states it ("water, liquid, lotion, juice" for 水), and its
dictionary keys, from the same database: its place in the Kangxi zidian, the Hanyu Da Zidian, Morohashi's
Dai Kan-Wa jiten, the Song edition of the Guangyun and Karlgren's
Grammata Serica Recensa, its phonetic series (Casey), its Cangjie and
four-corner codes, and its Cantonese readings. Each of those keys is also
a way in: the dictionary's name and the number (`Morohashi 14913`,
`GSR 535a`, `Kangxi 531.150`, `Guangyun 353.14`, `HDZ 21237.070`,
`phonetic 456`, `Cangjie YITD`, `four-corner 0090.4`) opens the card of
the one character it names, or lists every character that shares it (a
Karlgren series `GSR 535`, a Cangjie code, a Kangxi page), each a link to
its card. A bare number is read this way only when the choice names
the dictionary (`576a` with the choice "Karlgren (Grammata Serica)
number"; on the command line `nabu char 576a --as karlgren`); otherwise
it stays a sign-list number.

Something that is not a sign gets a plain answer saying so; a mistyped
sign name or Unicode name gets the nearest names, each a link.

An input can mean more than one thing: `qi` is a value of the cuneiform
sign KIN and the Mandarin reading of 七, 氣, 其 and hundreds of other
characters. The choice beside the box says what the input is read
as:

| Choice | Reads the input as |
|---|---|
| Any (the default) | every reading below that has an answer |
| Cuneiform value | a value of a cuneiform sign (`qi`, `szesz`, `idx`) |
| Sign name or list number | a cuneiform sign name or sign-list number (`KIN`, `MZL815`, `852`) |
| Hieroglyph (Gardiner code) | an Egyptian hieroglyph or its code (`G5`) |
| Han character | one Han character (`水`) |
| Han reading | Mandarin pinyin with or without the tone (`qi`, `qì`, `qi4`), or a Japanese on or kun reading (`タイ`, `ひと`, `TAI`, `hito`) |
| Identity | the glyph itself: its code point and Unicode name |
| Unicode code point or name | a code point (`U+10900`) or a Unicode name, whole or by its words (`PHOENICIAN LETTER ALF`, `fehu`) |
| Component (signs containing it) | every Han character, cuneiform compound or hieroglyph that contains all the components typed (`氵青` or `氵 青`, `AN`, `ŠEŠ KI`, `𒀭`, `N35`) |
| Sense (signs meaning it) | every cuneiform sign, hieroglyph and Han character one of whose glosses carries the words (`water`, `high water`) |
| Cantonese, Korean, Vietnamese reading | every Han character read so in that language (`seoi` or `seoi2`; `swu` or `수`; `thuy` or `thuỷ`) |
| Middle Chinese, Old Chinese reading | every Han character with that Baxter–Sagart reading (`syijX`; `*s.turʔ`) |
| Han dictionary number or code | a Han dictionary's name and number or code (`Morohashi 14913`, `GSR 535a`, `Cangjie YITD`) |
| Karlgren, Morohashi, Kangxi, Guangyun, Hanyu Da Zidian, phonetic series, Cangjie, four-corner | the bare number or code in that one dictionary (`576a`, `6053`, `727.020`, `353.14`, `21237.070`, `456`, `YITD`, `0090.4`) |

With "Any", each reading that answers is a section of its own, headed
by what it found and how many ("cuneiform value: KIN", "Han reading:
… Han characters read qi"); the first is open, the others open on a
click, and each offers to show only itself. A Han reading lists its
characters a page at a time, the characters the library's texts carry
most first; when the reading is pinyin, each tone held is a link that
keeps that tone only (5 is the neutral tone). The Han card's other
readings — Cantonese, Korean, Vietnamese, Middle and Old Chinese — are
asked by their own choice; a Cantonese tone number, Vietnamese tone
marks or Baxter's X and H keep only the readings spelled so.

A search by component, by sense or by one of those readings answers one
list, counted and grouped by script — cuneiform signs, Egyptian
hieroglyphs, Han characters — each sign a link to its own card, with
what answered beside it (the decomposition, the gloss and the
dictionary that gives it, the reading as spelled), a page at a time.
A hieroglyph is also named by its Gardiner code (𓈖 N35), since most
computers have no font for the signs added in Unicode 16.
"water" as a sense lists the cuneiform signs whose glosses say water,
the hieroglyphs whose function or picture is water, and the Han
characters defined as water, the exact glosses first and, among equals,
the characters the library's texts carry most. With "Any", these
searches answer only when nothing else does, so `AN` stays the
cuneiform sign and `water` is searched by sense.

The choice, the tone and the page are kept in the address, so any
answer can be bookmarked or linked. The command line takes the same
words (`nabu char qi --as han-reading`, `nabu char 氵青 --as component`).

### Concordance

Every line holding a word, with the word in a column of its own and the
words before and after it on either side, so usage can be read down the
page. Choose *the words* (the spelling you type) or *every form of a
lemma* (all inflected forms of a dictionary word). Above the lines, the
matches are counted by language, century and source; a click on a
language or a source narrows to it. *Before* and *After* order the lines
by the neighbouring word; the lines come a page at a time, and the shown
lines can be saved as a file (tab-separated, with each line's address,
language, date, source and licence). Each keyword opens its passage in
Read. The filters are the Search screen's, for the words and for a lemma
alike: language, source, years, century, place, kind of text and part of
the library; a click on a line's language, date, kind or place label
narrows the lines to it, from their first page.

The **Language** box, on this screen and on Search, takes a language code
(`lat`, `grc`) or a language with its stage (`lat:med` Medieval Latin,
`grc:koi` Koine Greek, `zho/lit` Literary Chinese). With a stage, the
lines are that language's passages in texts of that stage (or a narrower
one under it) — the same rule as the command line's lect filter — and
the count line names the stage ("Language: Medieval Latin 128"). A stage
the language registry does not hold is refused, the stages it holds
named. The other screens read the language alone and refuse a stage
with a sentence rather than drop it.

The keyword is found from the same terms the match used: `concremavit`,
`'concremavit'`, `"concremavit"`, `«concremavit»` give the same lines.
A match whose word cannot be found in its line as written is never drawn
as a line: it is listed under the lines ("1 match whose word could not
be shown in context") with a link to read it whole.

The page leaves out texts whose licence keeps them to private research
or forbids passing them on; when the concordance leaves matches out for
that reason it says how many, so its count can be told from the command
line's (which shows them on this machine).

Every card on these screens, and every concordance line, carries a
strip of labels: the text's language or language stage named in words
("Classical Latin", "Old Babylonian Akkadian"), coloured by its branch
of languages: Latin, Greek and the Germanic languages each have their
own colour, and all the stages of one language share it, so a page of
mixed results sorts by eye. Then come its date, kind of text, place and
licence, each where the library knows it. A dashed outline marks a
language stage assigned with less than full certainty; the colour is
never the only sign, since every label has its words.

### Descent

A word's line of descent, drawn as a tree. Type a word and, if you know
it, its language (`la` or `lat` for Latin, either form answering;
`ang` for Old English; `en` for English); a word looked up on the Dictionary screen has a *Descent* link
to the same drawing. The reconstructed root stands at the top, and the
line runs down the left to the word you asked, one step per row:
Proto-Indo-European \*ph₂tḗr, Proto-Germanic \*fadēr, Proto-West Germanic
\*fader, Old English fæder, Middle English fader, English father.

- **Every step is stated by a dictionary.** Each edge is drawn only
  where a dictionary the library holds states it, and it names that
  dictionary and its licence (hover the edge, or read the list below the
  drawing). A step no dictionary states is not drawn.
- **Inherited and borrowed look different.** An inherited step is a
  solid line; a borrowing is a dashed line with an arrow from the giving
  word to the borrowing one (Latin vinum ⇢ Proto-Germanic \*wīną, on the
  way to English wine); a derived step is dotted; a step whose kind the
  dictionary does not state is a thin grey line; cognates, which share an
  ancestor without coming one from the other, are dotted grey with no
  arrow.
- **Reconstructed forms** are starred and sit in dashed boxes.
- **Dates** in the strip on the left are the dates of each LANGUAGE in
  the library's language registry (Old English 450–1100 CE), never the
  date of the word itself. A reconstructed language has none.
- **The related words** listed under each step of the line are drawn
  beside it on the row below, the most attested first, five at a time;
  *+N more* opens the rest of that step, and *fewer* closes it again.
  The count at the top says how many words the same dictionaries name
  that are not drawn.
- **Links.** A word opens its entries on the Dictionary screen; the
  passage count on a word (gold-standard lemmas; `~` marks automatic
  lemmatization only) opens those passages in the Concordance. A **D**
  marks a word some dictionary holds as an entry.
- **Other entries.** When a word belongs to several unrelated lines (an
  English spelling that is also a Buginese word), the lines that do not
  join the drawn one are listed below it, each with *Draw from this
  entry*.

Below the drawing, *The same line, as a list* gives every drawn word in
order with its language, dates, the relation and the dictionary that
states it, for screen readers and for print. A narrow window scrolls the
drawing sideways rather than squeezing it.

**A letter's descent across scripts.** Type a single letter (`𐤀`, `A`,
`ᚠ`) and leave the language empty: the screen draws the letter's descent
with the same drawing — the same answer as `nabu char 𐤀 --descent` at
the command line. A sign card whose Translingual entry tells the letter's
descent has a *Descent across scripts* link to it.

- **Where it comes from.** English Wiktionary's character entries: the
  Translingual ones (the shelf `wiktionary-mul`) and the letter entries of
  every held language section (`wiktionary-phn` for Phoenician 𐤀 and its
  Descendants tree, `wiktionary-grc` for Ancient Greek Ω, `wiktionary-got`,
  `wiktionary-syc` …): an entry's Descendants list, and the wording of its
  etymology ("From the Etruscan letter 𐌀 (a), from the Ancient Greek
  letter Α (A, “alpha”), derived from the Phoenician letter 𐤀"), read
  phrase by phrase. A letter with no entry of its own is reached through
  the entries that name it; every shelf cited is named under the table.
- **Up and down.** The line down the left runs from the earliest letter
  the entries name to the letter asked; the letters derived from it sit
  on the row below it, and the other letters an ancestor gave rise to
  beside that ancestor, eight at a time — *+N more* opens that ancestor's
  own descent. The strip on the left names each letter's script and code
  point; there are no dates.
- **Lines.** A step the entry words as "from", "derived from" or
  "modified from" is solid; "ultimately from" is dotted; a letter listed
  among an entry's descendants is a thin grey line; a step the entry
  hedges ("Probably", "Possibly", "… or …") is drawn faint.
- **Links.** Each box opens the letter's sign card. *Draw the word …
  instead* reads the same input as a word.
- **The table.** *Every step, with the entry that states it* lists each
  step up and down with the letter's script, its romanization and name
  where the entry gives them, and the entries that state it — linked to
  the Dictionary — with the clause read from the etymology.
- **Limits.** Each step is what the cited entry says, not a ruling of
  the library; a step no held entry states is not drawn, and a letter the
  entries say nothing about says so.

### Lemma

A word's attestation over time, its spellings, its earliest attestations
and the dictionaries that hold it. Type a lemma (`hostis`, `λόγος`) or
any form of it and, if you know it, its language (`lat`, `grc`); a word
looked up on the Dictionary screen has a *Lemma* link to the same page.

- **A form opens its lemma.** A word that is no lemma (`tulit`) is read
  as a form: the page opens the first lemma it is a form of
  (`fero`), says so in a line at the top, and links the other lemmas the
  same spelling belongs to — under a language, a lemma some source
  verified before one only a lemmatizer proposed.
- **The chart by century** runs from the first attested century to the
  last, a century with nothing held left as an empty slot. It is drawn
  as occurrences per million lemmatized words of the same language and
  century, every source, where the library holds those totals, so a
  century the library holds more text of never makes the word look
  commoner; *passages* above the chart redraws it as plain counts. Hover
  a bar for its numbers. A century is the midpoint of the attesting
  document's date; the line under the table says how much of the
  language's text is dated at all.
- **The table** under the chart gives the same numbers century by
  century — passages with verified annotation, passages with automatic
  lemmatization, the rate per million and the words held — with the
  undated attestations last. Screen readers read the table; the drawing
  is hidden from them.
- **Spellings** lists the forms the lemma index holds under the lemma,
  as the index folds them (accents and case set aside), with the
  passages that carry each; each opens in the Concordance. First comes
  each stem verified annotation attests (a spelling's first three
  letters: fer-, tul- and lat- for fero) with its commonest spelling,
  so a suppletive stem stands on the first page however many endings
  the commonest stem has; then every verified spelling by its verified
  passages; then those only a lemmatizer proposed, whose errors (a
  form of another verb filed under this one) can outnumber the lemma's
  rarer true forms. The line above the list says how many spellings
  there are, how many are shown and how many are verified.
- **In the dictionaries** names every dictionary that holds the word,
  once each, with its headword, first gloss, the number of its entries
  under the word, the language and the licence; each opens the word in
  the Dictionary. Dictionaries held under a restricted licence are not
  listed.
- **Earliest attestations** lists the ten oldest passages by the date of
  their document, each with that date and its kind (composition, the
  object's own date, edition…), its labels and the word marked in the line;
  each opens in Read. They arrive a moment after the rest of the page.
  The count of attesting passages in undated documents follows; when it
  differs from the table's undated row, a line says why (the table is
  counted when the lemma tables are built, the count reads today's dates
  and only the passages the page shows); a passage marked *automatic* rests on automatic lemmatization — check
  the reading before citing it as the earliest. Restricted texts are
  never among them.

The command under the form, `nabu lemma WORD --lang CODE`, prints the
same curve in a terminal; `nabu lemma WORD --lang CODE --earliest 10`
prints the earliest passages instead.
### Witnesses

One reference of a work the library holds in several witnesses — the
New Testament in Greek, Latin, Gothic, Classical Armenian, Old Church
Slavonic and Old English, the Hebrew Bible and its versions, the Psalms
in their two numberings, the Avesta, the Kokinshū — shown as a synopsis
table. Type a reference in the work's own form: a verse (`MARK 4.14`), a
psalm (`PSA 22.1`), a poem (`KOKIN 2`), a whole chapter (`JON 1`) or a
range of verses in one book (`JON 1.1-1.16`). When more than one work
holds the reference, name the work in the second box (`nt` for the New
Testament, `ot`, `psalms`, `avesta`, `kokinshu`); the page's error
message names the works that hold it.

- **One row per witness that has the reference.** The row header is the
  witness's name (with its document's title beneath); the next cell is
  its label strip — the language or language stage by name, the date of
  the text where the library holds one, the kind of text, the place and
  the licence; the last cell is the text, each sentence with a *Read*
  link to it in context. At Mark 4.14 the rows read ὁ σπείρων τὸν λόγον
  σπείρει, qui seminat verbum seminat, sa saijands waurd saijiþ, сѣѩи
  слово сѣатъ, Se þe sæwð, word he sæwð, and the rest.
- **The witnesses with nothing there are counted, never listed.** The
  New Testament names over a thousand witnesses, most of them papyri and
  manuscripts that hold a few verses each; the sentence under the table
  says how many do not have the verse and how many are named but not yet
  in the library.
- **A sentence is not a verse.** A treebank's sentence that runs on into
  the next verse says so beside its text; a psalm numbered differently in
  a witness gives its own number beside the text.
- **A chapter or range** gives one table per verse, in order, at most
  200 verses.
- **Withheld witnesses** (held under a licence for private research) keep
  their row, with the reason in words instead of the text.
- A narrow window turns each row into a block, the cells one under
  another; a screen reader reads a real table, the witness's name as the
  header of its row.

**Cognates in this verse.** Under the synopsis, the words of different
witnesses that descend from one reconstructed root, as an etymological
dictionary the library holds gives it: at Mark 4.14 Gothic waurd, Old
English word and Latin verbum under Proto-Indo-European \*werdʰom, and
Gothic saian beside Old English sāwan under \*seh₁-. Each root carries
its language by name and its gloss; each word its language label, the
forms the text writes, and a *borrowed* mark where the dictionary calls
it a loan. A root of a Germanic proto-language met by a Slavic word is
likely a borrowing, not shared descent. Matches on very common words are
left out and counted. Few words are traced to a root so far: an empty
list is no sign that the words are unrelated.

**How each witness renders a word.** The last form takes a dictionary
form (lemma) of the base witness — the first witness of the work unless
you name another in the second box, which offers the witnesses of the
synopsis — and reads the whole work: for Greek λόγος in the New
Testament, Gothic waurd, Old Church Slavonic слово, Latin verbum and
sermo. For each witness that stores lemmas, its lemmas standing in the
same verses, each with the number of verses it shares and the Dice score
(1.00 = exactly the same verses). The witnesses are aligned verse by
verse, not word by word, so the first rows are the renderings and the
rest are the company they keep. Each lemma opens its passages in the
Concordance; the witnesses that give nothing (no lemmas stored, not in
the library, none of the verses held) are counted. A whole-work read
takes a few seconds.

### Places

The place card (`bin/nabu place NAME|ID`). Type an exact gazetteer name
(`Lilybaeum`; matching ignores case but never guesses: `Lilyb` finds
nothing), a Pleiades number (`462281`) or another gazetteer's reference
(`tm:2788`, `cigs:GIR`). A name several places carry gives one card each.

- **The place.** Its name, its reference (`pleiades:462281`) with a link to
  the gazetteer's page, the other references asserted to be the same place
  (each opening its card), the kind of place, the periods it is attested
  in, its point, and the gazetteer's licence.
- **Documents here.** Two counts, by source, each source opening its
  card: the documents whose source records the place by its number, and
  the documents placed there by their source or by a matching decision in
  the place registry (one count per document). Where a source's
  documents are placed there in another role than where they were written
  or found (a letter's sender place, its destination, where it was
  received), the row says how many and in what role.
- **By century.** A table of the same documents century by century, each
  in the century of its earliest date; the undated are counted under it.
  The command prints the same line under its card.
- **Mentioned without an identifier.** Documents whose findspot text
  names the place but carry no gazetteer number, counted apart and never
  added to the place's own documents.
- **Search the texts found or written here** opens Search with the place
  filled in; type the words to look for.

On Read, a passage whose document has a findspot shows it under *Where it
was found*, a link to this card; a place the document holds in another
role says it beside the name (*Jerusalem (destination)*).

### People

Every passage that names someone (`bin/nabu entity NAME`). Type the name
as written in one language, three letters or more (`Κροῖσος`,
`Esarhaddon`). Three ways of finding it are counted together, a passage
once: the names an edition marks in its text, every form a lemmatized
text gives the name (Κροίσου, Κροίσῳ), and the listed forms as whole
words elsewhere. The card says what that covers and what it cannot — a
form no lemmatized text attests, the name in another script, a namesake.
Add other forms or other-language names under *Also as*, separated by
commas (`croesus`); narrow to one source under *Source*. The card gives
the documents naming the person most and the first thirty passages, each
with its labels and a link into Read, each source opening its card.
Beside it, *Person records of NAME* draws the records of exactly that
name in the held prosopographies (`bin/nabu person NAME`: CBDB, EDH's
persons, DPRR, PNA, Syriaca.org and the other person indexes), the first
ten homonyms with the total said: each record's authority and id, its
names, life or index years, dynasty and the authority's own fields, and
the texts it cites with how many are held — a held one opening in Read.
*In the catalogue* then lists the values of the documents' own records
that name the person (a ruler, an author, a recipient…), each with the
sources cataloguing it and their documents — catalogue strings, not
persons. Should the person records not answer, the card falls back on
its own short list of the people of that name whose records give a year,
with their life dates (Plato, 427–347 BCE).
Where the name is an author's, the card ends with *Works by NAME held*
(`bin/nabu list --works --author NAME`): each work with the number of
copies the library holds, a work held once opening in Read.
Passages under a private licence are counted and not shown.

### Languages

The list of held languages (`bin/nabu language --list`) and each
language's card (`bin/nabu language CODE`).

- **The list** names every language with texts held, with its documents,
  verified lemma rows and dictionaries; typing in the box filters it by
  name or code, and the tick adds the languages held only in
  dictionaries. Each name opens the card.
- **The card**: the name, the family, the line of descent through the
  language registry (Latin ← Proto-Italic ← Indo-European, each step
  opening its own card), the curated note (or the family's, said so), the
  research desks whose sources hold it, and the collections that file the
  code as another stage. Then what the library holds — documents,
  passages, verified lemma rows, etymology links — the dictionaries on
  its shelf with their entries, and the documents by source.
- **Stages**: a table, oldest first, of every stage the registry names
  with its dates (*ca.* where the dates are conventional; a reconstructed
  stage starred) and the documents filed under it — a stage with nothing
  held is listed with 0 — then the registers and the documents with no
  stage given. Each stage opens Search kept to that stage.
- **Search its texts** and **Look a word up in its dictionaries** open
  those screens kept to the language.

Any code the library meets works, the etymology codes included
(`zle-ort`). Every language label on every screen — on a search hit, a
passage, a dictionary entry — and the language on Read's panel open this
card.

### Holdings

Every source the library holds (`bin/nabu list`), under the headings of
the map of sources (`bin/nabu list --sources`): Greek & Latin, Biblical &
Near Eastern, Slavic, Celtic and the rest. Each row gives the documents,
passages and dictionary entries, the licence classes and the start of
the source's description; typing in the box filters by source, language
code or a word of the description. A source held for private research is
named and counted, never opened.

A source opens its card (`bin/nabu list SOURCE`): its description, its
counts, its passages by language (each language opening its card), the
span of its dated documents, its licence in the source's own words, its
facets and dictionaries, a status line (`bin/nabu status SOURCE`: the
date the library last read it, and what the last check of its upstream
found, with that check's date), then its documents fifty at a time with *Earlier
documents* and *Later documents*, each opening in Read. On Read, the
passage's source under *Where it came from* opens this card.

*The kinds of text the library holds* (`#kinds`, `bin/nabu kind census`)
opens the census of the kind axis: every class of text (letter, funerary,
legal, literary/narrative…), the largest first, with its documents and
the sources holding it, beside the documents no class covers (a source
that cannot tell, a value awaiting a rule, an open vocabulary). A class
opens its sources, each with its documents (`bin/nabu kind census
--class CLASS`), and *search its texts* opens Search kept to that kind.
The curators' worklists of upstream values awaiting a rule (`--unmapped`,
`--uncovered`) stay at the command line.

### Statistics

Four counts over the library, one panel at a time, chosen by the links
at the top of the screen (the address keeps the panel: `#stats?panel=…`).
Each table carries the numbers the command prints; an index your library
has not built yet is said in one plain line.

- **Collocates** (`bin/nabu collocates`): a lemma and its language →
  the lemmas found with it more often than their own frequency would
  lead you to expect, ranked by logDice, with the passages they share
  and their own passages. *Together* means in the same passage (a verse,
  a sentence, a section as the source cuts it); a passage of more than
  80 lemmas (a chapter or a page) is left out, since it holds every
  frequent word of the language. Each collocate opens the
  passages holding both lemmas, each with its labels and licence and
  opening in Read. *Word forms* — or a window, a source, a date or a
  century, which only word forms take — counts the words of the text
  within a few words of it (five either side unless the window says
  otherwise), scored by logDice, log-likelihood or mutual information;
  a large language is read through an even sample, and the page says how
  many passages were read and marks with ≈ the totals estimated. *Tier*
  names the part of the library read (core, the printed books of
  1500–1800, or all); *Lemmas* one grade (gold: checked by hand; silver:
  automatic). *Together at least* is the floor (default 5).
- **Keywords** (`bin/nabu keywords`): the words commoner in A than in B.
  A is a language, narrowed by a century and a source; B is named by a
  century, a language or a source, which combine. Or set documents
  against documents: their addresses, separated by spaces, under *A:
  documents* and *B: documents*. Each row gives the count in A and in B,
  G² (how sure the difference is; 10.83 is p < 0.001) and the log ratio
  (how big it is; 1 is twice as frequent in A); the lines above the table
  say what was counted on each side and every rule the list was read by.
- **Frequency list** (`bin/nabu freq`): the commonest words of a
  language, a source or one document, with each count and its rate per
  million words; *Lemmas* lists dictionary forms instead. A large scope
  is read through a sample of passages, said so with its size and seed
  (*Sample seed* draws another). A word opens Search, a lemma its Lemma
  page.
- **By century** (the table of `bin/nabu vocab --by-century`): how many
  dated documents hold a word in each century, and — for one word or one
  prefix (`στρατηγ*`) — the words counted and their rate per million
  words of the dated documents of that century in the same language. A
  link opens the lines in the Concordance. A document counts in the
  century of its earliest date; one dated over more than two centuries
  (a papyrus "I – VI"), a fragment collection, testimonia or doubtful
  work dated only by its author's era, or a document whose date is that
  of another text on the same object is counted in no century: the last
  row, *not placed in a century*, holds them, and the total counts them.
  The command shown is `nabu vocab --by-century` with the same word and
  filters.

A text's vocabulary profile against the whole library (`bin/nabu vocab
URN`: its distinctive words and its hapax legomena) is on the Vocabulary
screen, and so is the dated library itself by century, with no word.

### Sign by sign

Cuneiform transliteration read token by token through the Oracc Sign
List (`bin/nabu signs`): type lines of transliteration (`lugal-e
{d}en-lil2-ra`; the ASCII spellings fold, `sz` → š, `s,` → ṣ, `u2` → u₂)
or give the address of a tablet or a line of the cuneiform corpora
(CDLI, Oracc, eBL, ETCSL). *Language* keeps the readings marked for one
language (`sux`, `akk`); *ETCSL* reads the ETCSL spelling (`c` → š, `j` →
ŋ), and is taken by itself for an ETCSL address. Each token is a small
card: the sign drawn from its code point, the value as read, the sign's
name — which opens its card on the Signs screen — and one status: *one
sign*; *the sign named* (a value with its sign given, valueₓ(SIGN));
*one of several signs*, each listed; *a sign not in Unicode*; *broken*
(x, [...]); *not in the sign list*. Determinatives ({d}, {gesz}) are
marked. A tablet shows its licence class beside its address; the sign
list's licence is named under the reading. A long tablet shows its first
lines and says how many it has. Transliteration typed into the one box
is searched, and *sign by sign* is offered beside the search. Install a
font with the cuneiform signs (see *Fonts for signs*) to see the glyphs.
### Vocabulary

Five answers of the command line in five tabs. Each list has a button
that saves it as a tab-separated file, built in the page.

- **A text's words** (`bin/nabu vocab URN`). Type the address of a
  document, a passage or a range of one
  (`urn:nabu:proiel:caes-gal`). The screen gives how many of its words
  carry a lemma, its distinct lemmas and how many it uses once; the
  table of its most distinctive lemmas — used there far more than in the
  rest of the library, ranked by a log-odds score — with each lemma's
  count in the text and in the library, each opening the Lemma screen;
  and the first lemmas it uses only once. Lemmas come from the treebanks,
  the lemmatized editions and the lemma layers: a text without any says
  so and names the languages that have them; a text lemmatized by a
  lemma layer is counted by passage (a layer gives each passage its
  lemmas, not each word) and compared with the same layer across the
  library, as the screen says. A text held under a restricted licence is
  named, not profiled.
- **By century** (`bin/nabu vocab --by-century [WORD]`). The dated
  library century by century. Press **Count** with the box empty for the
  shape of the dated holdings — how many dated documents each century
  holds; type a word or a prefix (`στρατηγ*`) for how many of them hold
  it, and for one word or one prefix the matching words and their rate
  per million words of the century. *Language*, *Licence class*
  (`open`, `attribution`), *From*, *To*, *Century*, *Place*
  (`oxyrhynch%`) and the part of the library narrow it. A document counts
  in the century of its earliest year; undated documents are not
  counted, and the screen says how many dated documents span more than
  one century. Documents counted in no century close the table in a row
  of their own, *not placed in a century*, with a line saying why, and
  the saved table carries that row too. A word opens its lines in the
  Concordance.
- **Word senses** (`bin/nabu sense TERM`). The passages whose words are
  annotated with a numbered word sense — the Digital Corpus of
  Sanskrit's words cite the senses of its sense list. Type a sense's
  number (59344) or its name (finger; `%` stands for any letters); tick
  *also inside the gloss* to match a word of the sense's gloss ("linear
  measure"); a source narrows it. The screen lists the senses found, each
  with its gloss, its passage count and its entry, then the passages,
  each with the annotated words and their sense numbers, twenty at a time
  (a link shows fifty).
- **Formulas** (`bin/nabu formulas SCOPE`). The runs of words a
  tradition repeats. Type a source (`aspr`) or the start of an address
  (`urn:cts:greekLit:tlg0012`, the Iliad and the Odyssey); *Language*
  keeps one language of a source that holds translations too, *Words*
  sets the length of a run (2 to 8, four by default) and *At least* how
  often it must recur (three by default). The screen counts the passages
  and words read, then lists the runs repeated most, ranked by count
  times length, each with its count and its first three places, each
  opening in Read; a work held in several editions is counted once. The
  words are shown as the index folds them, accents and marks taken off.
  The page mines up to 300,000 passages at once: a larger source is
  answered with its size and the command that mines it, and a source or
  range holding restricted texts is left to the command line.
- **Your notes** (`bin/nabu note --list`). The notes you wrote with
  `bin/nabu note`, oldest first, twenty at a time, each with its topic,
  date and tags and a link to what it is written on (a language note to
  the language's card); *A topic* narrows them. A note on a text held
  under a restricted licence is counted, not shown.

### Saved sets

A result set keeps the answer to a search, a concordance or a lemma as
it was: the command, every filter, the library state it ran on (the
identifier `bin/nabu cite` prints), the total and every address. At the
command line it is saved by adding `--save NAME`; on the pages, from the
box *Keep these results as a set* under the command on Search,
Concordance and Lemma: type a name (letters, digits, `-`, `_` and `.`)
and press **Save as a set**. The server runs the command shown with
`--save NAME` itself, so the set holds exactly what that command prints
— a search its first page of hits, a concordance its lines with the
total of matching passages — and it is written where a terminal writes
it, in your own folder `local/saved-sets/`, which a rebuild never
touches. A name already used is replaced, after the page asks.

The Saved sets screen lists every set (`bin/nabu rerun --list`): its
name, total, the date it was saved, the library state it ran on, its
command and the line to cite it. **Run again** runs it on today's library
(`bin/nabu rerun NAME`) and shows the command's report: the two library
states, the total before and after, and the addresses added and gone, or
*unchanged*. **Open on its screen** asks the same question on Search,
Concordance or Lemma. A server opened to other machines
(`--open-to-network`) lists the sets but neither saves nor runs them.

The command line has no way yet to use a saved set as a filter of
another search, so neither do the pages.

## From the page to the command line

Every screen shows, under its form and as soon as an answer is drawn, a
box headed *The same from the command line*: the `nabu` command that
gives the same answer in a terminal, in a fixed-width face, with a
**Copy** button (it says *Copied.*, or selects the command when the
browser refuses the clipboard) and a *How to run this* link to the
[Quickstart](https://arvicco.github.io/nabu/quickstart/). The pages are
meant as a way in: what the reader does with the mouse, the box shows as
a command to type next time.

- **Every field is an option.** The words typed are the command's
  argument; each box or choice of the form is its option (`--lang`,
  `--source`, `--sort`, `--as` …), and so is the number of results the
  page asks for (`--limit 20` on Search, `--limit 10` on the Dictionary).
  A setting the page leaves to the program is written only where the
  command's own default differs: the Concordance draws 40 characters of
  context either side, as the command does, so no `--width` appears.
- **Quoted as a shell needs it.** A phrase in double quotes goes inside
  single quotes (`nabu search '"arma virumque"' --limit 20`); a word with
  an apostrophe goes in double quotes (`nabu search "Rome's"`); Greek,
  Hebrew, cuneiform and Han characters stand as typed; a year before the
  common era is joined to its option (`--from=-300`).
- **It follows the page.** *Later lines* in the Concordance, another
  order, another reading of a sign, a narrower tone, or the translation
  opened beside a passage (`nabu show … --parallel`, which picks the same
  counterpart; a language chosen on the page is named after it) each replace the line with the command for what is
  now shown.
- **Built by the program, never by the page.** The command comes with
  the answer from the same tool that answered, written from the request
  it ran, so it cannot drift from what was shown; an AI assistant
  connected to the library receives the same command with each answer.
  The suite runs every such command through the real command table
  against a test library and checks it gives the same texts in the same
  order.

**What the command line cannot do yet.** Where the page does something
no option of the command does, the box says so in a sentence under the
command, and the command shown is the nearest that gives the same texts:

| On the page | At the command line |
|---|---|
| A Concordance page after the first | prints the lines from the first |
| A document or translation cut short | prints every line |
| A page of a long Han reading list | lists every character at once |
| A Descent node opened (*+N more*) or *Draw from this entry* | prints the line of descent as text, from every entry that names the word |
| The first cognate sets of a long list (Witnesses) | prints every verse and root found, up to 200 at once |
| *How many, by century* on Search, the table by century (Statistics) | the command shown is `nabu vocab --by-century`, which prints the table; the concordance command prints the lines |

**Every command has its screen, or a reason.** The suite holds the
screens level with the reader commands: `config/mcp_parity.yml` names,
for every reader command, the screen that answers it and the server
routes it calls, every option the screen offers, and the reason for each
option it does not offer (`bin/rake mcp:parity` prints the table). A new
command or option without a screen fails the suite until it gets one or
a stated reason.

## Stop it

Press **Ctrl-C** in the window where you typed the command. The pages in
the browser stop answering; closing the browser tab alone does not stop
the server.

## Another port

```
bin/nabu server --port 9000
```

listens on port 9000 exactly (and stops with a message if that port is
taken). `--port 0` takes any free port.

## Without opening the browser

```
bin/nabu server --no-browser
```

prints the address and does not open it; copy it into the browser you
prefer.

## Fonts for signs

Every sign is printed with its code point and catalogue codes beside the
glyph, so where your computer lacks a font for it a box shows next to the
answer, never instead of it. Fonts that help: Noto Sans Egyptian
Hieroglyphs and Noto Sans Cuneiform (macOS ships both; Linux packages
them; both are free downloads), and Segoe UI Historic (ships with Windows
10 and 11). No font covers the hieroglyphs added in Unicode 16 yet. The
same applies to rare scripts in Search and Read: the text is always there,
the font decides how it looks.

## What is not shown, and why

- **Texts held under a restricted licence are never shown.** Some
  sources were given for private research only, or under terms that
  forbid passing them on; the library keeps them, but these pages
  withhold them entirely, the same way an AI assistant connected to the
  library never receives them. The footer of every page says so. To read
  them, use the command line on your own computer (`bin/nabu show`), where
  their terms are stated with them.
- **Nothing outside this computer is reached.** The pages fetch no
  script, font or picture from the internet; the links to a text's
  upstream (its home site) open only when you click them.
- **Nothing is changed.** The server opens every part of the library
  read-only: no button on these pages syncs, edits or deletes anything.
  Growing and updating the library stays on the command line
  (`bin/nabu sync`). The one write is a result set you save, which the
  command line's own `--save` makes in `local/saved-sets/`; a server
  opened to the network neither saves nor runs one.
- **Long answers are bounded.** A search shows its first twenty hits, a
  concordance a page of lines at a time, and each says how many there
  are; refine the question or page on for the rest.

Other computers on your network cannot open the pages. A `--bind` option
exists for that, and it is refused unless `--open-to-network` is given
too; then the server's first line warns that anyone on the network can
read every open text. Restricted texts stay withheld either way.

## Where its answers come from

The pages ask the same read-only tools an AI assistant uses when it is
connected to your library, inside the same program, so the pages and an
assistant give the same answer to the same question. The command line
prints the same facts too: `bin/nabu search`, `show`, `define`, `char`,
`concord`, `etym`, `lemma`, `align`, `cognates`, `place`, `entity`,
`language`, `list`, `collocates`, `keywords`, `freq`, `vocab`, `signs`,
`sense`, `formulas`, `note --list` and `rerun` are the commands behind
the screens. The Vocabulary and
Saved sets screens read the same query code those commands use (no
assistant tool gives a text's vocabulary, the formulas, your notes or the
saved sets yet), and the word senses come from the search tool.

If you sync or rebuild the library while the server runs, the pages say
so in a line at the top: the answers come from the new state, and a
restart makes sure every part is current. If a newer version of Nabu
is installed while the server runs, the pages say that too; stop the
server and start it again.

## Reporting a fault

Open an issue at <https://github.com/arvicco/nabu/issues> with:

- the address shown in the browser's address bar (the part after `#`
  says which screen and which question);
- what you expected and what the page showed (a screenshot helps);
- the version, which the footer of every page names, and your operating
  system and browser.

A security problem is reported privately instead, as
[SECURITY.md](../../SECURITY.md) describes.
