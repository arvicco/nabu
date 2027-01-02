# Changelog

Changes that reach a reader of Nabu, release by release. The notes of
each published release are on the GitHub releases page and in the
site's News; this file starts with the changes since 1.9.0
(2026-11-25). Counts are as of the date given beside them.

## Unreleased

Changes merged since 1.9.0 (2026-11-25), as of 2027-01-02. Every count
below is true of the tree on the date given beside it.

### Highlights

- **Sources:** the registry holds 871 rows (414 at 1.9.0): 446 sources and 11 feature modules added — among them `edcs`, `corpus-coranicum`, `lane-lexicon`, `ycoe`, `rea`, `iospe`, `diplomatarium-norvegicum`, `cherokee-nt`, `middle-turkic`, `coptot`, `platts`, `steingass` and 109 on the etymology and dictionary desk.
- **Nabu Server** (`nabu server`), new: a local, read-only web front end with 16 screens, each printing the `nabu` command it ran.
- **Reading the corpus:** the token query (`search --tokens`), collocates, keywords, frequency lists and counts by century with rates per million; attestations per dictionary sense; a concordance by word sense; `nabu cite`.
- **Knowing what a hit is:** the print tier (books of 1500–1800, read only on `--tier print|all`) and a text-quality label on every source (`--quality`, `--min-quality`); restorations print in Leiden brackets; approximate dates read as approximate.
- **The assistant (MCP) server** serves 24 tools (14 at 1.9.0); ten are new.
- **Running a library:** tracked runs (`nabu runs`) with run requests (`nabu requests`, `yes`, `no`), backups in verified generations (`nabu backup`), a library carried to another machine on a drive (`nabu reconstruct receive`), and rebuilds that project the machine-made lemmas themselves.
- **Install:** an offline Windows route (a gems zip on each release) and the demo as a one-file bundle for the Claude desktop app.
- **Upgrading needs a full `nabu rebuild`:** 21 catalogue and 4 ledger migrations add derived tables only a rebuild fills, and the shared parsing core, the fold rules and the index core changed under every source (see *Upgrading* at the end).

### The local web front end

`nabu server` opens Nabu Server in the browser, for local installs. It
listens on 127.0.0.1 (port 8790 or a free one; `--port`, `--no-browser`,
`--bind` with `--open-to-network`), its routes are read-only, it fetches
nothing from the network and needs no build step. One box at the top of
every screen takes a word, a reference, a sign, a place, a language or a
source, opens the screen that answers it and links the other readings
(`nabu clarify` prints the same decision). The screens:

- Search; Read (the passage centred, paged both ways, with its source,
  licence, date, the `nabu cite` text and a panel of parallels,
  cross-references, citing dictionary entries and other translators).
- Dictionary, with the attestations under each sense; Signs (sign and
  character cards); Descent (a word's descent, and a letter's across
  scripts); Lemma (attestation by century, spellings, dictionaries,
  earliest passages).
- Concordance (sorting, counts by language, century and source, paging,
  saving the shown lines as a file); Witnesses (verse synopsis, cognates,
  lemma renderings).
- The Places, People, Languages and Holdings cards.

Every card carries a label strip (language and lect, date, kind, place,
licence), and every screen prints the equivalent `nabu` command.

- **Nabu Server: Search and Concordance.** Both screens offer the part of
  the library (core, the printed books of 1500–1800, or everything), the
  text kept by quality (any, edited only, edited or hand-transcribed, no
  uncorrected OCR — a result not edited carries its label), a
  century, a place and a kind of text; Search adds every form of a lemma
  and shows the passages, how many (`search --count`) or how many by
  century with the rate per million words (`vocab --by-century`); the
  Concordance takes these filters for a lemma as for a word. A click on a
  result's language, date, kind or place label keeps only the results
  that share it; an arrow beside the language and the place opens its
  card. The People card lists the works held by an author of that name,
  and a source's Holdings card says when it was last read and what the
  last upstream check found. The command shown for a count carries no
  page size.
- **Nabu Server: Statistics and Sign by sign.** A Statistics screen
  counts in four panels — a lemma's collocates (or a word's, within a
  window), keywords of one part of the library against another, a
  frequency list, a word by century with its rate per million — each a
  table of the numbers `collocates`, `keywords`, `freq` and `vocab
  --by-century` print. A Sign by sign screen reads cuneiform
  transliteration, or a tablet by its address, token by token through
  the Oracc Sign List, each sign opening its card (`nabu signs`); the one
  box offers transliteration sign by sign, and the sign tool's answers
  carry their command.
- **Nabu Server: Vocabulary and Saved sets.** Two more screens. Vocabulary
  gives, in four tabs, a text's most distinctive lemmas and those it uses
  once (`vocab`), the passages annotated with a word sense (`sense`), the
  word runs a source or a work repeats (`formulas`, up to 300,000
  passages on the page) and your own notes (`note --list`), each list
  saved as a file. Saved sets lists the result sets saved with `--save`,
  runs one again on today's library (`rerun`) and opens it on its screen;
  a box under the command on Search, Concordance and Lemma saves what that
  command prints, the server running it with `--save`. The server's
  start line now reads "Reads the library; writes only the result sets
  you save."
- **Nabu Server: every reader command has its screen, or a reason.**
  The Vocabulary screen gains a By century tab, `vocab --by-century`
  itself: the dated library century by century with the box empty, or a
  word across it, under a language, a licence class, years, a century, a
  place and the part of the library (the `/api/dated` route). The People
  screen draws the person records of the name (`nabu person`): each
  record's authority, names, years, dynasty and own fields, the texts it
  cites with the held ones opening in Read, and the catalogue's values
  naming the person. Holdings opens *the kinds of text the library holds*
  (`#kinds`, `nabu kind census`): every class with its documents and
  sources, a class opening its sources and a search of its texts. Under
  *how many, by century* on Search and the By century panel of
  Statistics, the command shown is now `nabu vocab --by-century` with the
  same word and filters, no longer `nabu concord … --limit 1`. The suite
  holds the screens level with the commands: `config/mcp_parity.yml`
  names each reader command's screen and routes, every option a screen
  offers and the reason for each it does not, and fails on a command or
  option with neither, on a declaration that no longer holds and on a
  route no screen calls (`rake mcp:parity` prints the table).
- **The sense desk's command.** The line under a word-sense answer, on
  the page and for an assistant, is now `nabu sense TERM` (with
  `--gloss`, `--source`, `--limit`), not a word search with a note.


### Reader faults mended

- **`eltec-srp` admits Драгутин Ранковић's Славко (1902).** Its author
  died in 1956 and came out of copyright on 1 January 2027 (life + 70);
  the source holds 97 of its 100 novels.
- **EDH titles read the dash.** EDH's dump escapes the dash between an
  inscription's ancient and modern findspot twice, and titles and hit
  lines printed `Epitaph from Cumae, bei &ndash; Cuma, bei (…)`. The
  title now reads `Cumae, bei – Cuma, bei` (about 68,000 titles; at
  the next re-parse of `edh`).
- **An approximate date reads as approximate.** A date its source gives
  as approximate — a manuscript's "Around 1362", a catalogue's
  "c. 1500", "um 600" — printed as an exact year on the hit line
  (`· 1362 CE (artifact)`), and the document card glossed it with the
  papyri's certainty vocabulary (`(probable — hgv "circa")`). The hit
  line now reads `ca. 1362 CE (artifact)` (the assistant's search and
  label payloads carry the same span and `circa: true`), and the card
  reads `date: ca. 1362 CE (the source's "Around 1362")`; JSul.III.01's
  "mid-19th century" and the Makhzan and DIO dates their sources write
  "c." or "um" are marked circa the same way.
- **A sentence held in two treebanks of one source is counted once.**
  Herodotus is in both of Universal Dependencies' Greek treebanks
  (UD_Ancient_Greek-Perseus and UD_Ancient_Greek-PROIEL), and the
  library-wide gold totals and the published gold-lemma tables counted
  each such sentence twice — about 810 sentences and 10,500 gold lemma
  rows; Gudea's cylinders, edited in two Oracc projects, added 27 lines.
  `config/same_sentence.yml` now lists the sources that hold one text in
  several collections of their own (`editions:`), and their copies are
  counted per collection. The totals move when `rake
  builders:same_sentence` runs.
- **A widely dated text is no longer counted early.** The counts by
  century (`vocab --by-century`, the concordance's `by_century`, the
  server's *By century* table) placed a document dated to a range in
  its earliest century, so a mummy label dated "I – VI" counted among
  first-century documents and fragment collections carrying only their
  author's era — Aeschylus' fragments, whose edition quotes Athenagoras;
  Polybius' fragments; the Greek fragments of Jubilees — put the
  vocabulary of their later quoting authors centuries before it existed
  (Χριστιαν* in Greek showed rows before the common era). Now a range
  over two centuries is counted in no century; so are the works the TLG
  canon titles as fragments or testimonia or marks spurious or doubtful
  (with every edition of the same work), and the documents
  `config/century_placement.yml` names with the source of each ruling (a
  Corinthian stone whose date is that of an erased Latin dedication, not
  of the Christian epitaph cut over it). They close the table in a row
  of their own, "not placed in a century", with their words and rate,
  and stay in the total; no date is changed and every search finds what
  it found before. The words per century the rate divides by follow the
  same rule (`rake builders:century_words`, then `rake
  builders:century_terms`); until they are counted again the rate is
  withheld with a line saying why. The concordance's lines and its tally
  of the lines read follow the same rule: a line of such a document shows
  "not placed in a century" instead of a century, so one answer never
  places a document both nowhere and in its first century. In
  `nabu server` the row closes the tables by century on the Statistics,
  Vocabulary and Search screens alike.
- **A re-read passage is found by its substrings at once.** In the
  Chinese, Japanese and Korean shelves a search for part of a run of
  characters reads the bigram index, which a sync left as the last
  rebuild built it: a passage whose text or language a re-read changed
  answered there under its old form until the next rebuild. A sync now
  rewrites those rows in the bigram index too, up to 10,000 changed
  passages a run (a larger change is left to the rebuild, with a line
  saying so). The fourteen hyangga of the Samguk yusa, now Old Korean,
  are found by `search 東京明期月良 --lang oko` and left out under
  `--lang lzh`. `index refresh SLUG --document URN` re-derives the
  named documents' rows in every index, for a row an index missed
  before this change.
- **Restored text is shown as restored.** An editor's restorations print
  in Leiden brackets wherever a passage is read — `show`, search hits,
  concordance lines and the assistant tools: letters supplied where the
  stone or papyrus is lost in square brackets (θάρσ[ει]), letters the
  carver or scribe left out in angle brackets. This covers the Ugaritic
  tablets of CUC (KTU 1.3 III 1 reads "ttpp . anhb[m . d alp . šd]"; about
  3,600 of its 9,390 lines), the EpiDoc inscriptions of IIP, EDR, EDB, AIO,
  I.Sicily, IOSPE, USEP, IRCyr, IRT, AshLI, ECG, EtruLab, ItAnt, OG(H)AM,
  RIIG, ArmEpiC and EDH, and the papyri of the DDbDP and DCLP (P.Oxy. I 119
  line 7 reads παρὰ [σ]οῦ, line 3 the scribe's omitted ⟨με⟩). A
  search finds every word it found before: a word with a bracket inside
  is indexed whole. Reaches the library as each source is re-read.
- **A person card lists the texts you can open first.** `nabu person`
  and `nabu_person` show the held texts before the bare citations, each
  part in the authority's order: Ephrem's card (Syriaca, 245 texts) now
  opens on the Hymns on Nisibis instead of ten unheld hagiographies.
- **Which sources hold a kind of document.** `nabu kind census --class
  letter` (and `class` on `nabu_kind` and the `/api/kind` route) lists the
  sources holding a class family with their documents, the largest
  first: the letters lead with CDLI and the Duke Databank's papyri.
- **A dictionary's entries list in the dictionary's own order.** `nabu
  list SOURCE --entries` and the list tool read each dictionary in the
  order of its pages, not its entry ids as strings: Lewis & Short opens
  A, a, ā, Aaron, where it opened A, a, abaculus, abjungo, Adria.
- **The sign tool shows the signs.** `nabu_signs` and the `/api/signs`
  route give each line its signs as glyphs (`glyphs`: 𒉌 𒉡 𒀭 for
  i₃-nu an), as `nabu signs` prints them, beside the codepoints.
- **A lemma hit names its licence class.** `search --lemma` (and a
  morphology walk) prints on each hit's line the labels a plain hit
  carries — language, date, kind, place, licence class. The class is
  the lemma row's: where a lemma layer of a stricter licence is laid on
  an open text (the lemmatized Pāli canon on SuttaCentral), the line
  reads `nc (the lemma row's; the passage is open)`, and the assistant's
  and the server's hit carry `passage_license_class` beside
  `license_class`.
- **A common sign's card answers in about half the time.** The corpus
  line of a cuneiform sign card (`nabu char 𒀭`, the sign tool, the Signs
  screen) counts its commonest spellings — d, an and der, 22 million
  holders between them — in forked shares of the index instead of one
  after another: 1.4 s on the command line where it took 3.0 s, with the
  same counts.
- **A phrase held only in the printed books answers at once.** When no
  match of a search is in the tier or under the filters asked for
  (`search "Of Mans First Disobedience"`: 1,281 matches, all in the
  print tier), the matches are no longer ranked first: ranking counted
  every holder of "of", 2.1 s of a 2.9 s answer, now 0.7 s. The answer
  and its notes are unchanged.
- **A lemma's paradigm comes first among its spellings.** The lemma
  page's spellings (`nabu_lemma`'s `forms`, the server's Lemma screen)
  open with each stem verified annotation attests (a spelling's first
  three letters) and its commonest spelling, then every verified
  spelling by its verified passages (`gold_passages`), then those only
  a lemmatizer proposed; `forms_gold` and `forms_stems` count them. With
  the Latin machine lemmas indexed, fero's forty most attested
  spellings were thirty-nine of fer- (some of them ferveo's, ferio's
  and ferreus's) and lata; they now open ferre, tulit, lata.
- **The earliest attestations of the commonest lemmas answer inside the
  card budget.** `lemma sum --lang lat --earliest 5` (and `search
  --lemma … --sort date`) reads from the early end: the lemma card's
  tables name the centuries and sources holding the lemma, oldest
  first, and only those sources' documents are dated and probed until
  the page is full; the undated count is the card's own, with the
  passages a reader may not see judged one by one. 0.75 s where it took
  2.2–2.7 s, with the same answer.
- **Common words with few matches rank in a fraction of the time.** A
  search of plain words, one of them very common, with up to 5,000
  matches is ranked by computing the index's own relevance score for
  those matches, with the common words' counts taken in parallel: `search
  "Of Mans First Disobedience" --tier print` in 1.5 s (3.0 s), "the
  quality of mercy is not strained" in 1.7 s of ranking where it took
  5.9 s. The order is the index's, score for score.
  A word with a spelling variant (v/u, j/i) or an apostrophe no longer
  sends the search back to the slow rank: "Voi ch'ascoltate in rime
  sparse il suono" answers in 1.0 s (5.7 s), "Gloria in excelsis Deo et
  in terra pax hominibus bonae voluntatis" in 1.3 s (11.8 s).
- **A text held twice answers a search once.** The Classical Tibetan
  treebank re-holds four SOAS Tibetan texts at sentence grain, and seven
  texts of the parsed Old and Middle French corpus stand on the same
  print edition as the BFM's (Roland, Marie de France's lais, Clari,
  Aucassin et Nicolette, the Agnes and Eustace lives, Commynes): both
  holdings answered every search. Now, on the command line and for the
  assistant, a document its own record declares the same edition as
  another gives way on a page where that one has hits, with a note
  naming it and the `--source` that lists it ("Rollant" in Old French:
  17 hits left out). A record that names a different edition (Yvain,
  Alexis, the Quinze joies) is a second witness, and both stay.
- **The parallel corpus names its texts.** MITRA-parallel's work pairs
  were titled by DharmaNexus file ids only ("SA_K05_bsu049_u ∥ Tōhoku 12
  — Sanskrit"). Search hits and `show` cards, `--parallel` included, on
  the command line, for the assistant and on the server's Search and Read
  screens, now give each side the library holds its
  edition's title after the id: "Tōhoku 12: The Perfection of Wisdom in
  Eight Thousand Lines (sher phyin brgyad stong pa)", "Taishō 237, fasc.
  001: 金剛般若波羅蜜經". The Sanskrit and BDRC ids stay ids until the
  corpus's own catalogues are read.
- **A lemma the filters leave out is no longer called "not a lemma".**
  `search --lemma ꜥnḫ --lect egy:dem` came back empty and said "ꜥnḫ is
  not a lemma here — it is a form of Ꜥnḫ.y", though 3,081 passages carry
  the lemma ꜥnḫ: the hint for an inflected form also fired on a lemma
  that is itself spelled so. Now an empty lemma search on a word that is
  a lemma says the filters or the tier left out its passages, and names
  the other lemmas the spelling belongs to (command line and assistant).
- **Authors and dates read as the source writes them.** The Tale of
  Dracula (Russian Wikisource) named its author "~предположительно Фёдор
  Курицын", the wiki template's no-link mark included; it now reads
  "предположительно Фёдор Курицын", the page's own words in the page's
  order, less the mark, and the hedge is kept in the document's
  `attribution`. In the Vienna
  Bede (Gloss-ViBe) a parallel gloss from the Angers, Karlsruhe or St
  Gallen manuscript showed the Vienna codex's date, 767–833; the file
  dates none of those manuscripts, so each chapter's parallel glosses
  are now a document of their own, undated and saying why
  (`urn:nabu:gloss-vibe:VII-parallel:Ang.50a03`, formerly
  `…:VII:Ang.50a03`). The Czech hymn "Hospodine, pomiluj ny!" was dated
  1959, the print year of the hymnal the page was keyed from, and
  Dalimil's chronicle 1877, its edition's year; they now carry their
  composition dates, labelled so (the 10th–11th century; the early 14th
  century), and the edition year dates only the later Czech works.

### Searching

- **Vowel signs and viramas are letters.** The search fold stripped
  every nonspacing mark, and in the Brahmic scripts (Devanagari outside
  Sanskrit, Bengali, Tamil, Telugu, Kannada, Malayalam, Sinhala, Thai,
  Burmese, Khmer, Tibetan outside the Tibetan shelves and the rest of
  the family) those marks are dependent vowel signs, viramas, nasal
  signs and tone marks: Tamil நீதி "justice" and நதி "river" were one
  word, and 691 headwords of the Madras Tamil Lexicon shared a key with
  another. The marks are now kept: `define நீதி --dictionary
  madras-lexicon` gives the one entry "Equity, justice", where it also
  gave நதி's "Bowing, salutation". The full-text index keeps such a
  word whole instead of cutting it at each vowel sign, so `search நீதி
  --lang tam` finds the word நீதி, not every passage where a ந and a த
  stand apart by a sign. A word typed as the text spells it is found as
  before; a word typed without its vowel signs no longer reaches the
  marked spelling. Sanskrit and Classical Tibetan, transcoded to IAST
  and Wylie first, fold as before; Hebrew and Arabic points, Greek and
  Latin accents and the Vedic accents are still folded away. Takes
  effect at the next full rebuild; until then a library answers as it
  did (it records the fold it was built with, and queries and syncs
  follow it).
- **Quechua ĉ and ŝ are letters of their own.** In the LANGAS editors'
  transliteration of colonial Quechua, ĉ and ŝ are letters of their
  own; the index folded them to c and s, so `search pacha --source
  langas` also found the colonial vocabularies' "Paca" and "paça", and a
  query spelt with ĉ matched c and ç. Inside the index they are now
  kept apart; a search confined to LANGAS or to `--lang qwc` with ĉ or
  ŝ finds only ĉ or ŝ, and the colonial spelling's s and ss are also
  read as ŝ (`search ñiscap --source langas` finds ñiŝqap). Takes
  effect at the next full rebuild; until then LANGAS answers as it did.
- **Korean and Middle Korean: tone dots and mixed script.** A Middle
  Korean print's side-dot tone marks no longer have to be typed:
  `search 나랏말ᄊᆞ미` finds the Hunmin chŏngŭm ŏnhae's 나랏〮말〯ᄊᆞ미〮,
  and the dotted spelling still finds it. Where the text joins a hangul
  particle to the hanja (國之語音이), the two are separate words, so
  `search 國之語音` finds the passage and `search '"國之語音이"'` still
  finds the phrase as printed. Applies to text in `ko`, `okm` and `oko`;
  Literary Chinese is unchanged. Takes effect for each source when it is
  next parsed.
- **The print tier on every lane.** `search --count`, `--scan`, `--near`,
  `--lemma`, `--fuzzy`, `--similar`, the translation, annotation and gloss
  lanes, the term-less browse, `concord` and `vocab --by-century` read the
  core by default and take `--tier core|print|all`; totals for `all` name
  both parts.
- **Edited text, transcription or raw OCR: the label and the filter.**
  Every source in the registry states its text quality: `edited` (an
  edition, a curated database, an annotated corpus), `transcribed` (keyed
  by hand from the print or manuscript), `corrected-ocr`, `machine-read`
  (read from the scans by a language model), `raw-ocr` (OCR or
  handwriting recognition as the engine read it) or `machine-translated`.
  A search or concordance hit from a source not edited carries its label
  (`· raw-ocr` on the hit line, `[raw-ocr]` on a concordance line);
  `show`, `status SOURCE` and `list SOURCE` state every source's label,
  and the `list` census marks the rows not edited. `search` and `concord`
  take `--quality edited,transcribed` and `--min-quality QUALITY` (the
  ladder edited > transcribed > corrected-ocr > machine-read > raw-ocr >
  machine-translated) on the plain text, lemma, near, scan, count and
  browse lanes; the other lanes refuse them in a sentence. Nothing is
  re-indexed: the label is read from the registry as the page is drawn.
- New options on `nabu search`: `--count`, `--scan` (also with `--lemma`),
  `--by-work`, `--gloss`, `--loans CODE`, `--date-basis attributed`,
  `--translations` (also searches translations held as sibling editions
  and returns the original passage), `--signset`, and `--save NAME` with
  `nabu rerun NAME` for saved result sets (a query that starts with "-",
  typed after `--`, is rerun and cited after `--` too).
- **The token query.** `search --tokens PATTERN --lang L` (or `--source`)
  asks the annotated texts word by word in the bracket notation of CQP and
  Sketch Engine: `--tokens '[pos="ADP"] [case="dat" & number="pl"]' --lang
  got` lists every preposition followed by a dative plural in the Gothic
  Bible, one line per match with the matched words marked and their lemma,
  part of speech and morphology. Conditions on the word, the lemma, the
  Universal Dependencies part of speech (PROIEL and AGDT tags read in the
  same names), the treebank's own tag and the `--morph` features; up to six
  adjacent words of one sentence; `--count` totals matches and passages.
  The same query is the assistant's `tokens` argument and the Search
  screen's *a word pattern*; docs/token-query.md tables the keys each
  treebank family stores. Each line names the treebank's own reference
  (`JOHN 1.1`, `MATT_7.15`; `ref` in JSON) before the address. A common
  lemma in a bracket (`[lemma="ἐν"] [lemma="ἀρχή"] --source proiel`) is
  found: the walk anchors on the pattern's rarest lemma and keeps it to
  the named source, where it read 50,000 passages of other sources and
  answered "no matches"; an empty page now says when the walk stopped;
  `lemma="εἰμί"` finds PROIEL's numbered `εἰμί#1`. The help no longer says
  that `--morph` needs `--lemma`.
- `--lemma` and `--near` combine with `--from`, `--to`, `--century`,
  `--date-basis`, `--place`, `--kind`, `--lect` and `--facet`;
  `--lemma … --sort date` orders hits by date.
- Every filtered lane (proximity, fuzzy, translations, annotations,
  glosses) reads on to a full page or says where it stopped ("these are
  all" or "stopped at the limit of N matches scanned"); filtered searches
  no longer answer "no matches" when matches exist; `--exact` and `--word`
  under a language return a full page.
- A multi-word search containing a very frequent word, and a quoted
  phrase of very common words, answer in about a second where they could
  run for minutes.
- Language aliases resolve (`--lang dan` finds text stored under `da`;
  `--lang bo` finds Classical Tibetan and says so). A phrase typed in
  Tibetan script is read as its syllables, so the passages that hold it
  lead the page and the same query gives the same page.
- A word an edition splits with a line stroke or an editor's bracket is
  found when typed with the stroke, and is one word in the index from the
  next rebuild. Universal Dependencies treebanks keep the translations
  and original readings in their sentence comments, and these are
  searchable.
- `--json` on `search`, `concord`, `lemma`, `define` and `etym`.
- **Ugaritic consonants are kept apart.** In `search` and `concord` (and the
  assistant's tools), a Ugaritic line — and one of Hurrian in the Ugaritic
  alphabet, Phoenician, Punic, Ancient North or Old South Arabian — stands
  only with the consonants as typed: `concord ḫlm --source cuc` gives the
  one line of ḫlm, not the 27 of hlm, ḥlm and ḫlm; `tn` is no longer `ṯn`.
  A note counts the lines set aside by the form they hold; `--fold` brings
  them back, and when nothing holds the word as typed the folded lines are
  served, said so. Other languages keep the diacritic-blind fold.
  `search --count` counts the same way: `search ḫlm --lang uga --count`
  gives the passages that hold ḫlm, with the note of those set aside —
  and so do the assistant's `nabu_search` with `count` or `total` and the
  number of matches on the server's Search screen, which counted the
  folded lines; `fold: true` counts them back there too.
- **A word typed in the Ugaritic alphabet is read.** `search 𐎁𐎓𐎍`,
  `concord 𐎁𐎓𐎍` and `define 𐎁𐎓𐎍` read it as bʿl, the transliteration
  the texts and glossaries are held in, and say so.
- **Column-and-line citations resolve.** `clarify "KTU 1.4 IV 41"` (also
  `iv 41`, `IV.41`, `1.4:IV:41`) names line 41 of column IV of KTU 1.4;
  it no longer offers KTU 1.41 or 1.141.


### Dictionaries, lemmas and corpus statistics

- **Lemma search over the ETCBC Syriac Corpus.** Its lexemes (every
  word of the Peshitta books, Ephrem, Pseudo-Methodius and the rest)
  are lemma rows in Syriac script: `search --lemma ܐܠܗ --source
  etcbc-syriac`. The ETCBC lexeme is the bare stem, so the emphatic
  ܐܠܗܐ is a form of it, and `search --lemma ܐܠܗܐ` says so. Each word
  carries the key as its lemma from the parse, so it reaches the
  library at the source's next re-parse.
- **Attestations per sense.** `define WORD --senses` lists, under each
  sense of a dictionary entry, the passages its own citations attest in
  the held texts, oldest first, with a coverage line (LSJ and Lewis &
  Short attach citations to senses; on a sample, 87% of LSJ's citations
  and 63% of Lewis & Short's resolve).
- **Josephus and Gellius citations no longer open the wrong passage.**
  LSJ cites Josephus by Whiston's chapter and section ("J. AJ 8.13.2")
  while the held editions number Niese's sections through the book, so
  such a citation now stays unresolved instead of opening section 2 of
  book 8. Lewis & Short's "Gell. 7, 17, 10" opens chapter 7.17, not
  7.10, where the Latin edition lacks the section. No citation whose
  section number is below its chapter's is read as a section counted
  through the book.
- **`etym` no longer answers a word with a look-alike in another
  script.** A word typed in Tibetan, Devanagari or Cyrillic script is
  also looked up in its transliteration, and that spelling now names the
  word of its own language only: `etym ཆོས` no longer offers the Kiranti
  chös- "hot" and the Nocte chŏs "fat". Typed in Latin letters, every
  spelling is asked as before.
- **Each reading of a joined lemma is a lemma of its own.** The
  Referenzkorpus Altdeutsch leaves an ambiguous word's analysis open:
  its lemma, part of speech and inflection list the readings joined by
  ¦ (a Latin est is "edere¦esse", VVFIN¦VAFIN). `lemma est --lang lat`
  used to list "edere¦esse" as a lemma. The lemma index now keys each
  reading as well as the whole, so `search --lemma esse` and `search
  --lemma edere` both find the word, `lemma est` answers edere and esse,
  and the lemma counts hold the word under each reading (some 62,000
  words of Old High German and Latin); `search --lemma "edere¦esse"`
  still finds it as typed. A join whose readings the index does not key
  is still set aside and named in the "set aside as noise" line. The
  ReA words reach the index at its next refresh (`nabu index refresh
  rea --whole-slice`).
- **A lemma with a homograph number is found by its bare form.** PROIEL
  and TOROT number a homograph's lemma (volo#1, εἰμί#1, ꙗко#1), and
  `search --lemma εἰμί --source proiel` found nothing. The lemma index
  now keys the numbered lemma and the bare one, so `search --lemma εἰμί`
  and `search --lemma εἰμί#1` both find the word; the lemma counts hold
  it under each. Takes effect at the next rebuild of the index.
- **`define`'s form tables go stale less often, and say why.** Each
  precompiled form table (Sanskrit, Latin, Tibetan verbs, Greek, and the
  published Greek, Old Norse and Old Irish form–lemma tables `lemma`
  reads) now goes stale only when the code that shapes its own rows
  changes — the fold rules, the table's build, or its own resolver —
  not when the lookup code beside it does, nor another table's
  resolver. A stale table's note names what moved ("is stale
  (normalize.rb moved since it was built)"). Tables built before this
  change read as stale once; `bundle exec rake builders:form_tables`
  rebuilds them.
- `nabu define` gains `--root ROOT` (Buckwalter, DMG or Arabic script),
  `--dictionary SLUG`, `--meaning WORD --lang L`, dictionary aliases
  ("L&S", "Monier-Williams"; "BDB" means the full lexicon), entries
  joined from a word's other stages, starred reconstructions
  (`define "*maCa" --lang map`), and `--limit` on the dictionary
  overview. A word a dictionary files under another spelling is found,
  labelled; open dictionaries rank before non-commercial ones; a Greek
  word without an entry falls back to the lemma bank; Levy's
  cross-references link; Akkadian forms with and without mimation join.
- `nabu lemma FORM --earliest N`; a form that is not a lemma is named as
  a form of its lemma ("tulit is a form of: fero"); `--lang` lists that
  language only, gold before silver.
- **Corpus statistics.** `nabu collocates LEMMA --lang CODE` (logDice;
  a window with `--window`, `--left`, `--right`; word forms where no lemma
  layer covers the scope with `--words`, ranked by `--measure
  logdice|ll|mi`); `nabu keywords --lang CODE
  --century N --against M` (G2; `--of` and `--against-of` compare one set
  of documents with another); `nabu freq` lists the most frequent word
  forms or lemmas of a language, a source or a document;
  `nabu vocab --by-century`; `vocab` folds language aliases. A passage of
  more than 80 lemmas is not a context for collocates: it is left out and
  counted in a note (with the Latin machine lemmas of whole chapters, res
  ranks publicus first). The word list of a text longer than the sample
  draws the sample from the text's own passages (καὶ, δὲ, τε lead the
  Iliad's 15,687 passages).
- `nabu etym` draws a descent tree.
- **A concordance by word sense.** `concord --sense ID|NAME` lists the
  lines of one dictionary sense where the corpus annotates token senses
  (the Digital Corpus of Sanskrit and the Vedic treebank): the keyword is
  the token that cites the sense, cut where that token is written, with
  its lemma at the line's end. `--lemma FORM` keeps that word's tokens in
  the sense and names the other words the sense is cited through; a name
  that names several senses is answered with their ids. Its last line
  reads "N lines of M matching passages citing the sense", the words of
  the other concordance footers.


### Reading, citing and comparing

- New: `nabu cite URN` (plain text, BibTeX, CSL-JSON; names the Patristic
  Text Archive's printed editions and says "translated by" for a
  translator); `nabu entity NAME` takes `--also NAME…`.
- `nabu show URN --context N` (lines around a passage), `--roots` (Lane's
  entries for a word's root) and `--parallel` (SuttaCentral parallels);
  long upstream-address lists are capped, `--long` shows all.
- `nabu concord` gains `--sort left1|left2|right1|right2|date|source`,
  `--sample N --seed S` and `--out FILE` (CSV or JSON lines, with a
  manifest); its totals and date-window counts are exact, and quoted and
  bracketed words are located.
- `nabu align` resolves a work by title or identifier
  (`align "Iliad 1.1"`), gains `--collate` and `--renderings LEMMA
  --work ID`, and names the first twelve absent witnesses (`--long` for
  all).
- **Parallels.** The interactive lookup is bounded (a long passage
  compares its rarest runs and says so), a hit names its document's
  other matching passages, and texts of the passage's own date are
  admitted to a short page.
- `nabu clarify` resolves misspelled and transposed titles
  ("Illiad 1.1", "Aenied 1.1").
- Text direction follows the script: transliterated Arabic, Hebrew,
  Aramaic and Persian are no longer set right to left.

### Signs and characters

- Linear A signs carry their number, value and Linear B counterpart and
  are found by number (`char AB01`); Old Italic letters carry their
  Raetic and Lepontic names and sounds; a rune's card quotes its stanzas
  of the Norwegian and Icelandic rune poems.
- `char LETTER --descent` traces a letter across scripts from the held
  Wiktionary entries, each step with the entry that states it.
- `nabu char … --as component|sense|cantonese|korean|vietnamese|middle-chinese|old-chinese`;
  sign lookups take `--as` qualifiers; the Han card is compact by
  default, `--long` for all of it.
- The Cherokee syllabary is a script of its own: a character's card
  carries its script note, and the text of the Cherokee New Testament
  (1860) is checked as Cherokee (it had no script before).

### What the library says it holds

- `nabu list lsj --entries --prefix μην`, `list SOURCE --loans`,
  `list --by-date`, `list --tier print`; `nabu status` prints one-line
  totals; `nabu changelog SOURCE` (`--last N`, `--run ID`, `--batch`)
  prints what each sync found: quarantined files, withdrawn documents,
  held stages.
- The cards read prepared tables or bounded walks: the lemma page's
  earliest passages, the concordance of a Han character, the entity card
  of a common name, `define --long`, the language card and list, `vocab`,
  `info`, `list`, `status`, `etym` and `place` (a place browse by pattern
  went from 211 s to under 1 s); `lemma` with morphology,
  `list --by-date`, parallels and the concordance answer in seconds
  where they took tens of seconds. A place held in another role (a
  letter's sender or destination) is labelled with its role. A name's
  card lists each text once, under the edition a reader can cite, and
  says in how many other documents it is held.
- The entity card of a very common name (`nabu entity Caesar`, nearly two
  hundred thousand passages) answers about a fifth faster: the texts
  table reads the same-sentence links only for the treebanks that hold
  them, and the passages are read in evenly dealt shares.
- Texts staged on the stages their dates and works name (Middle French,
  Old Icelandic, Jewish Palestinian Aramaic, Māhārāṣṭrī, Middle Tamil,
  Dano-Norwegian and others); the Quran's suras placed at Mecca or
  Medina; reversed date ranges refused at load; Hijri, world-era and
  Diocletian years of colophons converted; 117 more New Testament
  witnesses and Augustine's works dated; kinds for 850 Greek technical
  and commentary texts. Composition dates outrank edition years and were
  re-checked against handbooks; those of Greek and Latin works carry the
  source they were checked against.
- **Passages of extreme length.** `rake "passages:lengths[N]"` lists
  them; a load names them in its findings. The Old Spanish corpus,
  OpenITI, the Syriac corpus, GRETIL, the Statutes of the Realm,
  First1KGreek, the CLLG texts, the three TCP collections, the BFM and
  Corpus Corporum cite a unit that swallowed a whole book by the
  edition's own folios, pages, milestones or marks; every other citation
  is unchanged.
- Text restored to held sources (Livy 1–30, Sidonius, Diodorus, the
  Greek Anthology, Cicero's letters in English, 70 Māori newspaper
  pages); Livy no longer prints both readings of an editorial choice.
- **Three language stages from the registry.** Hebrew inscriptions dated
  before 135 CE (the Inscriptions of Israel/Palestine and five Hebrew
  epitaphs and amulets of the Epigraphic Corpus of Georgia) are filed as
  Second Temple Hebrew (`heb:sec`); the printed Year Books and law books
  of EEBO-TCP dated 1485–1733 as Law French (`xno:law`). Classical Telugu
  is now the literary register `te/cls`, no longer a dated stage
  `te:cls`, so a filter on `te:cls` should read `te/cls`.


### The assistant tools

- New tools: `nabu_lemma` (rates per million by century and stage),
  `nabu_entity`, `nabu_collocates`, `nabu_keywords`, `nabu_freq`,
  `nabu_list` (the census of sources, a source's card, and its documents,
  authors and works, paged, with exact totals), `nabu_language`,
  `nabu_vocab` (a text's vocabulary and the dated library by century),
  `nabu_person` (the person card) and `nabu_kind` (the kinds of document
  held).
- `nabu_show`'s `timeline.certainty` names a circa date's carrier
  `date-approximation` (it read `hgv-precision`, the papyri's grade,
  for a circa date from any source); HGV's own low and medium grades
  keep `hgv-precision`.
- `nabu_search` leaves the restricted and private licence classes out as
  it reads, not after: a page whose best hits are restricted fills with
  the open hits behind them, on the text, scan, proximity, lemma,
  fragment, translation, annotation and gloss-line lanes (an Old English
  `cyning` asked for 20 hits had answered 5).
- `etym` and `nabu_etym` read the list of languages the crosswalk covers
  only on a total miss: a word the dictionary shelf answers no longer
  walks every reflex row first (seconds on a first read).
- `nabu_search` and `nabu_concord` take `quality` and `min_quality`; a hit
  or line whose text is not edited carries `text_quality`, and
  `nabu_show` states every record's.
- `nabu_search` gains `scan`, `count`, `offset`, `total` and `tier`, and
  the command line's `exact`, `word`, `gold_only`, `loans` and `within`
  (`nabu_concord` takes `loans` too) and its searches by cuneiform sign
  (`sign`), character or sign set (`charset`, `signset`), Han character
  structure (`radical`, `strokes`, `char_component`) and token glosses
  (`gloss_lines`), and `fold`; `nabu_concord` takes `fold` and the
  concordance by word sense (`sense`); it returns `form_of` and an author
  per hit.
- `nabu_list` lists a dictionary's entries, a source's collections and
  its loan-origin census, and the dated library by century, and takes
  `tier`; `nabu_status` takes `tier`; `nabu_language` gives a language's
  curve by century and the multilingualism census; `nabu_show` gives
  the roots of a Quranic passage's words.
- `nabu_show` gains `author`, `license`, `upstream`, `works`, `context`,
  the citation text and a `document_url`.
- `nabu_define` gains `root`, `scheme`, `meaning`, `stages` and the
  attestations per sense (`attest`); `nabu_concord` the concordance
  options, counts, a date per row and `offset`; `nabu_align`
  `renderings`; `nabu_place` counts documents by century; `nabu_status`
  takes a source; `nabu_clarify` returns the route for an input.
- Hits and rows name the language, lect, family, branch, kind and place;
  results carry the library state and the equivalent command.
- Tool descriptions were cut from 64,243 to 19,253 characters; the full
  text answers `help: true`. Parallels are bounded and say when they
  stop early. The status tool answers in 0.04 s (was 56 s).
- Restart a running `nabu mcp` server after upgrading to get the new
  tools and keys.

### Sources added

446 sources and 11 feature modules. The 432 sources registered by
2026-12-30, counted under the first desk each serves: etymology and
dictionaries 109 (many of them Wiktionary shelves of ancient and
reconstructed languages), Classical 38, Germanic 35, Celtic 27,
Romance 27, Indic 24, Epigraphy 21, Biblical 18, Baltic 13, Hebrew 11,
Slavic 11, Uralic 11 (a new desk), Iranian 10, Arabic 9, Southeast
Asia 8, Americas 7, Hittite 6, Italic 6, Japonic 6, Egyptian 5,
Ethiopic 5, Turkic 5, Mongolic 4, Tibetan 4, Syriac 3, Buddhist 2,
Cuneiform 2, Korean 2, Africa 1, Sinitic 1; one more is a grant-gated
research source outside the public desks. Among them: the
Epigraphik-Datenbank Clauss/Slaby; the Quran with the Corpus
Coranicum's manuscripts and variant readings; Lane's Arabic–English
Lexicon; the York, Helsinki and Penn–Helsinki corpora of English; the
Referenzkorpus Altdeutsch; Musisque Deoque; the electronic Babylonian
Library; the Cologne Sanskrit dictionaries; Du Cange, Jastrow and the
Sefaria lexicons; the Welsh Prose manuscripts; Field's Hexapla in all
39 books; the Ancient Inscriptions of the Northern Black Sea (IOSPE,
third edition) with translations; the Masorah notes of eighteen
manuscripts linked to the Leningrad text; Levy's dictionaries of
rabbinic Hebrew and Targum Aramaic, with Krauss's loanwords; Universal
Dependencies for Ainu; Lupáč's Old Czech New Testament of 1440; the rune
poems; the Raetic and Lepontic character pages; the medieval works of
Catalan Wikisource; the Middle Dutch deeds of the aldermen of Antwerp,
1300–1357; every manuscript and print of the Dietsche Catoen and Karel
ende Elegast, verse by verse, with samples of Maerlant's Rijmbijbel;
the Tamil Lexicon of the University of Madras (1924–1936), from a copy of the Digital South Asia Library's text that
keeps one entry per spelling (107,450 entries; homographs beyond the one
kept are absent), its Tamil headwords also reached by the Lexicon's own
transliteration (`define kōṇ`). Its entries are stored unaltered: the
transliteration keeps the combining marks the copy writes (from the
next full rebuild; before it they were composed).

Italian Wikisource (`it-wikisource`): every text the wiki files under
the 12th to 15th centuries, about 7,100 pages after the next sync (744
before it: Boccaccio's Decameron in Massera's edition of 1927, Marco
Polo's Milione in its Tuscan version, Petrarch's Canzoniere and the
poems of Giacomo da Lentini, each dated by its work's composition): the
Ritmo cassinese and the first vernacular verse, the Sicilian and Tuscan lyric (Guinizelli, Cavalcanti,
Dante's Rime and Vita nuova, Guittone, Angiolieri), the Novellino,
Sacchetti, Villani and Compagni, the Fioretti, Bernardino's sermons,
Pulci and Boiardo, the medieval volgarizzamenti, and the Friulian
accounts and letters of Cividale and Udine (language `fur`). Each page
is dated by its header's year or century (or a translation's year) and
states its proofreading level and whether a scan stands behind it.
Modern translations, the editors' prefaces and notes, and the Commedia
(held from UD_Italian-Old) are left out.

The Cherokee New Testament of 1860 in Sequoyah's syllabary (`cherokee-nt`,
27 books, 7,957 verses from getBible) is the first Cherokee text and
the first syllabary in the library. A syllabary word is found whichever
case it is typed in (the old Cherokee letters, which Unicode now treats
as capitals, or the small letters).

The Coptic Old Testament in its manuscripts (`coptot`, not yet fetched):
the Göttingen Academy's Digital Edition of the Coptic Old Testament
transcribes each witness page by page and verse by verse — the Sahidic
codices and fragments above all, with Bohairic, Akhmimic, Lycopolitan,
Mesokemic and Fayyumic ones — under CC BY-SA 4.0. Each manuscript is one
document (`urn:nabu:coptot:sa-6:ps.1.1`), dated by the room's catalogue
and tagged with its dialect; the room's editorial reading texts are left
out, since the Sahidic one is already held through Coptic Scriptorium.

The Uppsala database of Middle Turkic documents (`middle-turkic`;
László Károly and Michał Németh, eds; CC BY 4.0) brings the first
Khwarezmian Turkic and Karaim texts: the fortune-telling book K1057
(copied around 1362) and the Uzunköprü Oguzname, and twelve Karaim Bible
manuscripts in Hebrew script, from the Crimean JSul.III.02 (1648–1687)
to 19th- and early 20th-century copies from Halych, Lutsk, Crimea and
Lithuania — in the editors' Latin transcription, folio by folio, with
the Hebrew verse cues as written. Each manuscript is dated and placed
from its own description, and each Karaim one is tagged Middle Karaim
with the variety its page names (Eastern, North-Western or
South-Western Karaim).

Diplomatarium Norvegicum (`diplomatarium-norvegicum`; the printed
volumes I–XXIII, Christiania/Oslo 1847–2011, as keyed by the
Dokumentasjonsprosjektet at the University of Oslo) brings the charters
and letters of medieval Norway, 991–1590: 19,113 letters in Latin, Old
and Middle Norwegian, Danish, Swedish, Middle Low German and German,
each cited as the series cites it (DN III 710), dated and placed from
its printed date and place of issue. For volumes I–XX the editors'
summaries, witness notes, dorse notes and footnotes come with each
letter; for the later volumes, whose editors died less than seventy
years ago or are living, only the letter, its date and place are taken.
It is read at one request a second, about five and a half hours.

`tartu-livonian`,
the University of Tartu Livonian corpus: Livonian folk texts written
down 1888–1943 in the editors' phonetic transcription and recordings of
the last speakers (2000, 2010), East, West and Salaca Livonian, every
word with its Livonian lemma and Estonian and English meaning (201
texts).

`gloss-vibe`, the Vienna Bede: Bede's De temporum ratione as
written in a manuscript of about 800, with its Latin glosses and the
Latin and Old Breton glosses of three other manuscripts on the same
words; its Old Irish glosses, already held from CorPH, are not loaded
again, and each chapter names the CorPH sentence that holds them.

`telamon`, the ancient Greek inscriptions of Bulgaria as Sofia
University's Telamon project re-encoded them from Mihailov's IGBulg:
172 inscriptions of Roman Thrace and Moesia — dedications, honours for
emperors and magistrates, epitaphs, milestones — line by line with the
restorations in square brackets as printed, every word lemmatized,
Bulgarian and English translations as sibling documents
(`urn:nabu:telamon:igbulg-1008-en`), the findspot linked to GeoNames
and Pleiades; non-commercial use (CC BY-NC 4.0).

`eltec-srp-ijk`, the
ijekavian companion of the Serbian ELTeC: 42 texts first printed
1867–1913 in Bosnia, Herzegovina, Dalmatia and Vojvodina — Kočić,
Ćorović, Milka Grgurova, Marko Car and others — novels, stories and
travel sketches; four texts whose authors' death years are unknown are
left out.

Five dictionaries of the Digital Dictionaries of South Asia (University
of Chicago) are ready to fetch, each read from the site's print pages so
that every printed entry is kept, homographs included: Platts's Urdu,
Classical Hindi and English dictionary of 1884 (`platts`), Steingass's
Persian–English dictionary of 1892 (`steingass`), Molesworth's Marathi
and English dictionary of 1857 (`molesworth`), Sheth's Prakrit–Hindi
Pāia-sadda-mahaṇṇavo of 1923–1928 (`paia-sadda-mahannavo`) and
Gundert's Malayalam and English dictionary of 1872 (`gundert`). Each
headword is found in its own script and by the transliteration the
dictionary prints (`define jang` reaches Platts's four جنگ entries),
with its grammar, etymology and the word's origin as the dictionary
marks it. Platts, Steingass and Molesworth are held non-commercially and
unaltered under the site's CC BY-NC-ND 2.0 licence.

The 14th-century Middle Dutch charters (`crm14`, not yet fetched): the
Corpus Van Reenen–Mulder of Pieter van Reenen and Maaike Mulder, 3,856
dated and localized charters of 1300–1401 from the whole Dutch-speaking
area, every word with its hand lemma and word class, read from
middelnederlands.nl. Each charter is one document
(`urn:nabu:crm14:p048p-1380-01`, its Kloeke code and number), divided
into the corpus's own sentences in the original spelling; each is dated
by its year and placed at its town with the corpus's coordinates, and
`search --lemma` reaches its words. Upstream states no licence; the
source is held for private research.

Twenty-nine more Wiktionary reconstruction shelves come from the held
Wiktionary extraction, 1,503 entries in all, each on the registry stage
minted for it — Proto-Indo-Aryan, Proto-Anatolian, Proto-Nuristani,
Proto-Scythian, Proto-Saka, Proto-Saka-Wakhi and Proto-Sarmatian;
Proto-Mordvinic, Proto-Mari, Proto-Mansi and Proto-Selkup; Proto-South
Dravidian I; Proto-Philippine, Proto-Rukai, Proto-Atayalic,
Proto-Chamic, Proto-Malayo-Chamic, Proto-Malayo-Sumbawan,
Proto-Central-Eastern and Proto-Eastern Malayo-Polynesian,
Proto-Micronesian, Proto-Nuclear and Proto-Eastern Polynesian;
Proto-Bahnaric, Proto-Kuki-Chin and Proto-Hmong-Mien; Proto-Nguni and
Proto-Yoruboid; Proto-North Iroquoian. `nabu define WORD --dictionary
wiktionary-<code>` reads each one.

Old Korean. The hyangga — the songs of Silla and early Koryŏ written in
hyangchal, Chinese characters used for Korean — are now staged as Old Korean (`oko`) where the library
holds them inside Literary Chinese books: the fourteen songs of the
Samguk yusa in the CBETA source take effect at that source's next parse;
the eleven songs of the Kyunyŏ-jŏn (1075) arrive with a new source,
`kabc-bj`, the Korean Buddhist collected works from Dongguk University's
archive (one page, held for private research).
A Kyunyŏ-jŏn song is one passage, a Samguk yusa song its print lines,
each named in the `hyangchal` annotation; the prose around them stays
Literary Chinese, and so does the language of their documents.
`search … --lang oko` finds the songs (the filter reads the passage's
own language; `--lang lzh` keeps to the prose). `nabu language oko`
names the documents that hold them — the Samguk yusa with its fourteen
songs, the Kyunyŏ-jŏn with its eleven — under "inside documents of
another language", and `nabu language --list` now lists a language
held only that way; the assistant's `language` tool carries the same
rows (`holdings.inside`, `passages_inside`).

Hittite tablets dated and placed. A new feature module, `hetkonk`,
holds Silvin Košak's Konkordanz der hethitischen Keilschrifttafeln
(Hethitologie-Portal Mainz, CC BY-SA 4.0): every Hittite tablet
fragment with its publication, CTH number, findspot and script date.
The timeline joins it to the held manuscripts of `tlhdig` and
`hittite-glossed` by publication siglum, so a manuscript shows its
script date as a band (Old Script ca. 1650–1500, Middle 1500–1350, New
and late New 1350–1180 BCE, labelled "attributed" and naming the
Konkordanz entry) and its findspot (the areas of Boğazköy as Ḫattuša;
Kayalıpınar, Kuşaklı and the other sites as named). `--from`/`--to`
and `--place` then reach these texts. A script date dates the
copy, not the language, so no Old/Middle/New Hittite stage is drawn
from it. The rows appear after `nabu sync hetkonk` and the next
builder pass.

### Running a library

- A sync stages its own source's dated documents by date band (what
  `lect infer-dates --source <slug>` does) once its dates are projected,
  so a source's first load reads its stages at once, not after the next
  rebuild. A failure there warns, names that command, and leaves the
  sync standing.
- The whole-library lemma rollup (run by every rebuild, `rake
  builders:refresh` and `rake builders:same_sentence`) reads in pieces of
  about four million lemma rows in passage order, prints one line a piece,
  and holds the catalogue's write window only for the closing swap of
  about a minute; a stop before the swap leaves the last build's table.
  It had become one statement reading in lemma order that ran past 54
  minutes. `rake builders:same_sentence` prices itself from the lemma
  index's row count and records it with its time.
- An edit to a file that cannot shape a stored row no longer marks the
  library for replay. The code a source's stamp depends on is computed
  from what the rebuild and that source's adapter actually reach (116
  shared files, down from 288), a per-source registry row (lemma keys,
  translation keys) counts for its source alone, and a migration that
  only adds a builder table moves no stamp. `rake stamps:rebless_by_diff`
  re-stamps every source whose row-shaping code is unchanged, keeps each
  stamp's time, and re-stamps the index and builder marks by the same
  proof.
- The hold on commits during a rebuild covers only the files the rebuild
  reads when it stamps, and it looks for the rebuild's process, not for
  the word in a commit message.
- The Münster New Testament manuscript room is no longer suspended: its
  crawl runs at the host's 10 s pace. A crawl whose last slice counted
  an empty list is priced from the list.

- **Tracked runs.** Long jobs run as tracked runs: `nabu runs` (list,
  `show ID`, `watch`, `start`, `stop`, `price KIND SCOPE`, `roster`,
  `others`, `reconcile`) with a card per run under `local/runs/`; `runs
  start sync SLUG` for a long first sync; `runs others` lists every other
  process that writes the library. Requested jobs are started or refused
  with `nabu yes NAME` / `nabu no NAME` and listed by `nabu requests`. A
  priced paced crawl started unattended (`NABU_RUN_BY=loop`) runs without
  a run request, however long: the runner stops it cleanly at 3× its
  price, and the next start resumes it. Its run card records who started
  it, no request and the price, and its log opens with an `UNASKED` line;
  it draws nothing from the hour budget of other long jobs, and `nabu
  runs price crawl SLUG` says so. An unpriced crawl still asks; its
  request's `--what` (the source's name and the price's basis) and
  `--follows` ("load SLUG") are written by the tool when not given.
- **A rebuild projects the machine-made lemmas itself.** `nabu rebuild`
  ends by projecting every language on the local-lemmas shelf (today
  Latin, Classical Syriac and Classical Tibetan) into the index it has
  just built, one stage per language, through the pass `nabu
  lemma-enrich LANG --index-only` runs. Nothing is left to run by hand
  after a rebuild: lemma search finds the Peshitta and the Kangyur again,
  and Latin keeps its silver counts. Each stage is priced in the plan the
  rebuild prints before it starts (from its last rebuild, else from the
  last `--index-only` run of that language) and in `--dry-run`, narrated
  in the run log, and recorded for the next plan; a projection that fails
  fails the run. `rebuild --incremental` projects a language again only
  where the run dropped its rows (the index re-derived whole, or a
  replayed source carrying that language) and says the others are kept.
  An absent or empty shelf costs one line. The two new lemma layers are
  `nabu lemma-enrich syc` (Classical Syriac lemmas from SEDRA) and `nabu
  lemma-enrich xct` (Classical Tibetan lemmas from ACTib), each with
  `--index-only`.
- **A full rebuild ends proven, with nothing left to run.** After the
  links, `nabu rebuild` now projects the lemma shelf, builds define's
  form tables and the lemma form index, gathers the planner statistics
  (after the projection, so they describe it), records what older
  replays quarantined, re-counts the vector coverage, records the
  library state, runs the verification (`rake rebuild:verify`) as its
  own stage — a failed check fails the run — and takes the backup when a
  backup volume is configured and mounted (otherwise one line says why
  not, and the run stands). Every stage is in the priced plan the
  rebuild prints before it starts, in run order. The last line reads
  `rebuild COMPLETED — … verified: N pass, … — nothing is left to run`.
- **A rebuild that stops after its loads is resumed, not re-run.** Each
  stage that returns is recorded; a run that fails in a later stage
  says `stopped in STAGE (reason); every stage before it is built —
  nabu rebuild --resume runs the rest`, and `nabu rebuild --resume`
  runs only the stages not yet done, under the same run record, without
  dropping anything. A run that stopped during its loads, or whose code
  has moved since, is refused with its reason. "Moved" is judged by the
  content of the code the stamps digest, not by the commit: a fix to the
  tail, the command or the documentation resumes (one line names the
  files changed outside the digest).
- **One command for the prepared tables a load leaves behind.** `rake
  builders:behind` names the passage strata, century terms, tier runs
  and findspot texts that a sync left behind, with what each lags, and
  refreshes exactly those (`[report]` names them only).
- **A rebuild refused for disk says when readers are the cause.** When
  `nabu server` or `nabu mcp` processes hold the old catalog and
  full-text files open, so that deleting them would free too little, the
  refusal names each process (pid, command, how much it holds), says how
  much space is available once they stop. A plain `nabu rebuild` then
  stops the library's own readers itself and, as its last act — also
  after a failed run — starts each `nabu server` again on the port it
  had, printing its address (a stdio `nabu mcp` comes back at its
  client's next call); `--keep-readers` refuses instead. Any other
  process holding the files is only named, with `kill PID` as the
  remedy.
- **A rebuild's replay is in the changelog.** `nabu changelog SOURCE`
  lists each replay of the source by a rebuild ("rebuild replay: 9079
  re-read, 27 quarantined") beside its syncs, with what it quarantined
  named under it; a replay that kept no names says how many it set
  aside. `rake rebuild:replay_findings` names, from the catalogue's own
  journal, what the latest rebuild's replays quarantined before replays
  kept their findings (`DRY_RUN=1` writes nothing).
- **Fewer edits mark the library for replay.** The code a source's stamp
  depends on is computed from what the rebuild and that source's adapter
  actually reach (116 shared files, down from 288); a per-source registry
  row (lemma keys, translation keys) counts for its source alone; a
  migration that only adds a builder table moves no stamp; and the
  derivation fingerprint no longer counts its own file, the reader-side
  and check code (the text-quality label, the tier list, the `nabu
  server` screens, the inspected-text detector, the run recorder), or the
  Wiktionary family's code list in what every source depends on, so an
  incremental rebuild is not priced as a full one after such a change.
  `rake stamps:rebless_by_diff` re-stamps every source whose row-shaping
  code is unchanged: per source, it proves that the stored stamp is the
  last full rebuild's own and that every file the source depends on is
  byte-identical since that commit, keeps each stamp's time, re-stamps
  the index and builder marks by the same proof, parses nothing and names
  every source it leaves dirty (`DRY_RUN=1` prints the table and writes
  nothing). `rake rebuild:verify` no longer fails stamps that read dirty
  only because code moved since the rebuild's commit: each is proven the
  rebuild's own (that commit's code reproduces it) and counted in one
  note, as are sources first loaded after the rebuild.
- `nabu backup` keeps verified, hard-linked generations (seven kept;
  `--status`).
- `nabu reconstruct` moves a library to another machine on a carried
  drive: `backupset --scope X --export DEST`, `receive DEST`, `check`,
  `verify --against M`, `positions`, `--whole`; with no argument it finds
  the export on mounted drives.
- Bare `nabu enable` (no names) shows the enabled set.
- `nabu sync` gains `--allow-whole-index`, `--reanalyze` and
  `--lock-wait` (`NABU_CATALOG_LOCK_WAIT`); `nabu sync --all` exits
  non-zero when a member fails; a sync started during a rebuild refuses
  in one line; a dictionary parse that would withdraw a large share of
  entries stops and waits. `nabu index refresh --whole-slice` keeps the
  old whole-slice refresh.
- Loading: a repeated passage id no longer costs a document where a
  reader opts into the numbering rule; a text that vanishes inside an
  edited upstream file is kept in the attic; a page that is not the item
  is recorded as not served, not refused for good.
- The Münster New Testament manuscript room's crawl runs at the host's
  10 s pace. A crawl whose last slice counted an empty list is priced
  from the list.
- New rake tasks: `windows:gems`, `scenarios:run`, `trickle:sample[SLUG]`,
  `mcp:parity`, `lects:ladders`, and builder refreshes (`builders:works`,
  `builders:kinds`, `builders:form_tables`, `builders:same_sentence`,
  `builders:passage_strata`, `builders:century_terms`,
  `builders:sign_search`, `builders:tier_runs`).
- **The published datasets (`nabu data build`).** A sentence held in
  several sources counts in the lemma and reflex tables under its
  highest-ranked openly licensed copy, so a non-commercial copy no longer
  removes it (the Hebrew Bible, GLAUx and DCS return to the lemma table);
  the curve and lemma tables publish one code per language; every
  multilingual dataset's `languages.csv` names each code its tables use;
  document dates carry their class (composition, artifact, edition); the
  lemma table's language list is read from the built table; the dataset
  index dates each dataset from its own first commit.

### Developing Nabu

- **Whether a change dirties the stamps, in seconds.** `rake
  stamps:digest_files` lists every file the derivation fingerprint
  digests, by component; `rake "stamps:touched[BASE]"` names which files
  changed since BASE fall inside it and in which component (adapters with
  the sources that read them), from git alone, and exits 1 when the shared
  core, a migration, the fold rules, the alignment table, the index core or
  the fingerprint's own formula changed.
- The hold on commits during a rebuild covers only the files the rebuild
  reads when it stamps, and it looks for the rebuild's process, not for
  the word in a commit message.
- **A push carrying a local time-zone offset is refused.** The git hook
  pack (`rake tools:hooks`) gains a pre-push check: every commit being
  pushed must carry `+0000` on its author and committer dates. A
  cherry-pick, a rebase or a merge that git concludes itself stamps the
  local zone and runs no commit hook; the refusal names each commit and
  prints the one rebase that mends the range (it keeps every author
  instant). Re-run `rake tools:hooks` to link the new hook.
- `rake boards:check` fails on an unread reply on a watched GitHub
  thread: each still-watched thread's timeline is read through `gh api`
  (read-only, one call per thread); a comment, a pull-request review or a
  close by someone else after the row's checked stamp, with no post of
  ours after it, fails the check, named with its link. A row's checked
  stamp may carry the sweep's UTC time (`checked 2026-12-27T13:05Z`). It
  re-renders a stale run-requests register itself and says so in a NOTE,
  instead of failing; a request asked past its gate is still a finding.

### Fetching

- A fetch asks for what its adapter names, at the adapter's own pace,
  under its own User-Agent; the library reads no robots file.
- Every Wikisource reader now reads a batch of pages to the end of the
  API's continuation: a batch past the API's size limit, or a page
  with more categories than one answer holds, no longer loses its
  later pages. No held source had lost any.
- Fetchers retry 502/503/504 and dropped connections; a paced read
  survives one item its upstream cannot serve; a fetch keeps the last
  good copy when an upstream archive arrives empty.
- A host that sends its certificate without the intermediate that issued
  it (kabc.dongguk.edu) is reached by a public intermediate kept in
  `config/certs/`, fetched from the certificate authority's own address
  and checked against the system roots; verification stays on. The suite
  turns red 30 days before a kept intermediate expires.
- The BDCamões source fetches again: its licence-agreement download
  raised an argument error when the shared redirect follower called it,
  so no sync of the source could start.

### Install and packaging

- Windows: a Quickstart section, a machine-checked first install
  (Ruby 3.3 and 4.0), and an offline route without rubygems.org — a gems
  zip (`nabu-windows-gems.zip`) attached to each release. A fixture name
  Windows cannot hold, drive-letter paths and a 1.9 GB gazetteer read
  were fixed.
- The demo as a one-file bundle (`nabu-ancient-corpora-<version>.mcpb`)
  for the Claude desktop app, attached to each release; it starts the
  published demo image and needs Docker. The registry listing offers it
  beside the container.
- The demo image publish proves an anonymous pull of both tags before
  it reports success, and fails when the image serves other tools than
  the bundle and the catalogue entry declare.
- The demo's listing texts (the registry entry, the bundle, Docker's
  catalogue file, the agent install guide) describe the tools it serves
  now: lemma profiles, collocates, keywords, frequency lists, browsing and
  the language desk beside search, concordance, dictionaries and
  alignment.


### Removed, and old spellings kept for this release only

- `nabu focus` is removed. It was kept as an alias of `enable` and
  `disable` "for one release", several releases ago; it now fails with a
  message naming the command that replaces each of its verbs.
- In the assistant tools, `tier` named two things: the index tier (core,
  print, all) and the lemma grade (gold, silver). The grade is now
  `lemma_tier`, as an argument of `nabu_collocates`, `nabu_keywords` and
  `nabu_freq` and as the key on silver lemma hits and concordance rows;
  `tier` given gold or silver, and a hit's `tier` key, are accepted in
  this release only.

### Upgrading

From 1.9.0, in this order:

1. **Stop the readers.** Stop any running `nabu mcp` or `nabu server`
   process: a running server keeps the old tool list and holds the old
   database files open.
2. **Migrations apply by themselves.** Catalogue migrations 057–083
   (061, 063, 066, 078, 079 and 081 are unused numbers) and
   history-ledger migrations 016–019 apply at the next write-path open.
   The ledger gains library states, backup runs, run findings and the
   documents each load wrote; the catalogue gains same-sentence links,
   works, the date class, place-card indexes, passage loans, the date
   census, licence overrides on source statistics, lemma rollup stages,
   denominators, token counts and their asserting source, a passages
   index, dictionary senses, words per century, sample strata,
   frequent-term counts, Han dictionary keys, the sign search index, the
   tier table, sign-list entries, the findspot texts of documents without
   a gazetteer id, and the running words per source.
3. **Move the vectors file.** Run `bin/nabu migrate-local` once: the
   semantic vectors move from `db/` into `local/`, where backups and a
   carried drive take them.
4. **Run a full rebuild** (`bin/nabu rebuild`; `--dry-run` prints the
   priced plan first). It is required, not optional: the new derived
   tables are filled only by a rebuild; the fold rules, the index core
   and the shared parsing code changed, so every source's stamp reads
   dirty and an incremental rebuild would replay the whole library
   anyway; and the changes that reach a source at its next parse
   (Leiden brackets, Korean tone dots, approximate dates, composition
   dates, the print tier) reach the whole library only this way. The
   rebuild also projects the machine-made lemmas of Latin, Classical
   Syriac and Classical Tibetan itself; nothing is left to run by hand
   after it.
5. **Restart** `nabu mcp` and `nabu server` to get the new tools and
   keys.

No new external tool is needed: the `rake tools:*` tasks are unchanged
since 1.9.0. Contributors re-run `rake tools:hooks` once to link the new
pre-push hook. The one removed command and the renamed assistant
argument are listed under *Removed, and old spellings kept for this
release only* above.
