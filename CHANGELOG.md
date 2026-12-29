# Changelog

Changes that reach a reader of Nabu, release by release. The notes of
each published release are on the GitHub releases page and in the
site's News; this file starts with the changes since 1.9.0
(2026-11-25). Counts are as of the date given beside them.

## Unreleased

Changes merged from 2026-11-25 to 2026-12-28.

### Added on 2026-12-29

- **Three language stages from the registry.** Hebrew inscriptions dated
  before 135 CE (the Inscriptions of Israel/Palestine and five Hebrew
  epitaphs and amulets of the Epigraphic Corpus of Georgia) are filed as
  Second Temple Hebrew (`heb:sec`); the printed Year Books and law books
  of EEBO-TCP dated 1485–1733 as Law French (`xno:law`). Classical Telugu
  is now the literary register `te/cls`, no longer a dated stage
  `te:cls`, so a filter on `te:cls` should read `te/cls`.
- **A concordance by word sense.** `concord --sense ID|NAME` lists the
  lines of one dictionary sense where the corpus annotates token senses
  (the Digital Corpus of Sanskrit and the Vedic treebank): the keyword is
  the token that cites the sense, cut where that token is written, with
  its lemma at the line's end. `--lemma FORM` keeps that word's tokens in
  the sense and names the other words the sense is cited through; a name
  that names several senses is answered with their ids.
- **Nabu Server: Search and Concordance.** Both screens offer the part of
  the library (core, the printed books of 1500–1800, or everything), a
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
### Ugaritic, mended on 2026-12-29

- **Column-and-line citations resolve.** `clarify "KTU 1.4 IV 41"` (also
  `iv 41`, `IV.41`, `1.4:IV:41`) names line 41 of column IV of KTU 1.4;
  it no longer offers KTU 1.41 or 1.141.
- **Ugaritic consonants are kept apart.** In `search` and `concord` (and the
  assistant's tools), a Ugaritic line — and one of Hurrian in the Ugaritic
  alphabet, Phoenician, Punic, Ancient North or Old South Arabian — stands
  only with the consonants as typed: `concord ḫlm --source cuc` gives the
  one line of ḫlm, not the 27 of hlm, ḥlm and ḫlm; `tn` is no longer `ṯn`.
  A note counts the lines set aside by the form they hold; `--fold` brings
  them back, and when nothing holds the word as typed the folded lines are
  served, said so. Other languages keep the diacritic-blind fold.
- **A word typed in the Ugaritic alphabet is read.** `search 𐎁𐎓𐎍`,
  `concord 𐎁𐎓𐎍` and `define 𐎁𐎓𐎍` read it as bʿl, the transliteration
  the texts and glossaries are held in, and say so.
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
- **The sense desk's command.** The line under a word-sense answer, on
  the page and for an assistant, is now `nabu sense TERM` (with
  `--gloss`, `--source`, `--limit`), not a word search with a note.

### Added on 2026-12-28

- **The print tier on every lane.** `search --count`, `--scan`, `--near`,
  `--lemma`, `--fuzzy`, `--similar`, the translation, annotation and gloss
  lanes, the term-less browse, `concord` and `vocab --by-century` read the
  core by default and take `--tier core|print|all`; totals for `all` name
  both parts.
- **Corpus statistics.** `collocates` takes a window (`--window`, `--left`,
  `--right`), word forms where no lemma layer covers the scope (`--words`)
  and three measures (`--measure logdice|ll|mi`); `keywords` compares one
  set of documents with another (`--of`, `--against-of`); the new
  `nabu freq` lists the most frequent word forms or lemmas of a language,
  a source or a document.
- **Attestations per sense.** `define WORD --senses` lists, under each
  sense of a dictionary entry, the passages its own citations attest in
  the held texts, oldest first, with a coverage line (LSJ and Lewis &
  Short attach citations to senses).
- **Parallels.** The interactive lookup is bounded (a long passage compares
  its rarest runs and says so), a hit names its document's other matching
  passages, and texts of the passage's own date are admitted to a short
  page.
- **Signs.** Linear A signs carry their number, value and Linear B
  counterpart and are found by number (`char AB01`); Old Italic letters
  carry their Raetic and Lepontic names and sounds; a rune's card quotes
  its stanzas of the Norwegian and Icelandic rune poems; `char LETTER
  --descent` traces a letter across scripts from the held Wiktionary
  entries, each step with the entry that states it.
- **Nabu Server.** Twelve screens: the Places, People, Languages and
  Holdings cards join the eight; one box at the top of every screen takes
  a word, a reference, a sign, a place, a language or a source, opens the
  screen that answers it and links the other readings (`nabu clarify`
  prints the same decision); the Descent screen draws a letter's descent;
  the Dictionary shows attestations under each sense.
- **The assistant tools.** Twenty-one: new are `nabu_language` and
  `nabu_freq`; `nabu_list` gives the census of sources and a source's
  card; `nabu_place` counts documents by century; `nabu_status` takes a
  source; `nabu_clarify` returns the route for an input.
- **Sources.** Field's Hexapla in all 39 books; the Ancient Inscriptions of
  the Northern Black Sea (IOSPE, third edition) with translations; the
  Masorah notes of eighteen manuscripts linked to the Leningrad text;
  Levy's dictionaries of rabbinic Hebrew and Targum Aramaic and Krauss's
  loanwords; Universal Dependencies for Ainu; Lupáč's Old Czech New
  Testament of 1440; the rune poems; the Raetic and Lepontic character
  pages; the medieval works of Catalan Wikisource.
- **Fixes.** A multi-word search containing a very frequent word answers
  in about a second where it could run for minutes; a place browse by
  pattern walks the place's documents (211 s to under 1 s); `define`,
  `status`, `list` and `etym` issue a fraction of their former statements;
  `vocab` folds language aliases; composition dates of Greek and Latin
  works carry the source they were checked against.
- **Run register.** `runs start sync SLUG` for a long first sync and
  `runs others` for every other process that writes the library.
- **Migrations.** 077 (the tier table) and 080 (sign-list entries); 078
  and 079 are unused numbers.

### Mended on 2026-12-28

- **Search.** A quoted phrase of very common words answers in about a
  second where it took half a minute; `--exact` and `--word` under a
  language return a full page; every filtered lane (proximity, fuzzy,
  translations, annotations, glosses) reads on to a full page or says
  where it stopped ("these are all" or "stopped at the limit of N matches
  scanned"). A word an edition splits with a line stroke or an editor's
  bracket is found when typed with the stroke, and is one word in the
  index from the next rebuild. `search --lang bo` finds Classical Tibetan
  and says so. A phrase typed in Tibetan script is read as its syllables,
  so the passages that hold it lead the page and the same query gives the
  same page.
- **Cards.** The lemma page's earliest passages, the concordance of a Han
  character, the entity card of a common name, `define --long`, the
  language card and list, `vocab`, `info`, `list` and `place` read
  prepared tables or bounded walks; five declared plan faults are gone
  from the plan check. A place held in another role (a letter's sender or
  destination) is labelled with its role. A name's card lists each text
  once, under the edition a reader can cite, and says in how many other
  documents it is held.
- **Dictionaries.** `define --senses` resolves more citations (LSJ 87% of
  a sample where it resolved 72%; Lewis & Short 63% from 55%); "BDB"
  means the full lexicon; a word a dictionary files under another spelling
  is found, labelled; open dictionaries rank before non-commercial ones;
  a Greek word without an entry falls back to the lemma bank; Levy's
  cross-references link; Akkadian forms with and without mimation join.
- **Citations.** `cite` names the Patristic Text Archive's printed
  editions and says "translated by" for a translator.
- **Passages of extreme length.** `rake "passages:lengths[N]"` lists them;
  a load names them in its findings. The Old Spanish corpus, OpenITI, the
  Syriac corpus, GRETIL, the Statutes of the Realm, First1KGreek, the
  CLLG texts, the three TCP collections, the BFM and Corpus Corporum cite
  a unit that swallowed a whole book by the edition's own folios, pages,
  milestones or marks; every other citation is unchanged.
- **What the library says it holds.** Texts staged on the stages their
  dates and works name (Middle French, Old Icelandic, Jewish Palestinian
  Aramaic, Māhārāṣṭrī, Middle Tamil, Dano-Norwegian and others); the
  Quran's suras placed at Mecca or Medina; reversed date ranges refused at
  load; Hijri, world-era and Diocletian years of colophons converted; 117
  more New Testament witnesses and Augustine's works dated; kinds for 850
  Greek technical and commentary texts.
- **Loading.** A repeated passage id no longer costs a document where a
  reader opts into the numbering rule; a text that vanishes inside an
  edited upstream file is kept in the attic; a page that is not the item
  is recorded as not served, not refused for good.
- **The published datasets (`nabu data build`).** A sentence held in
  several sources counts in the lemma and reflex tables under its
  highest-ranked openly licensed copy, so a non-commercial copy no longer
  removes it (the Hebrew Bible, GLAUx and DCS return to the lemma table);
  the curve and lemma tables publish one code per language; every
  multilingual dataset's `languages.csv` names each code its tables use;
  document dates carry their class (composition, artifact, edition); the
  lemma table's language list is read from the built table; the dataset
  index dates each dataset from its own first commit.

### Fetching: robots files are read by code

- Every fetch reads the host's robots file first (once per host per run)
  and refuses a path its all-agents group disallows, in one sentence that
  names the line; a group that names only AI crawlers does not bind. A
  stated Crawl-delay is kept between two requests to a host (up to 60 s).
  An exception is a dated line with its reason in
  `config/robots_rulings.yml` or the source's own file; none is declared.
  Git fetches are not web requests and are not checked.

### New commands and options

Reading and searching:

- `nabu search` gains `--count`, `--scan` (also with `--lemma`),
  `--by-work`, `--gloss`, `--loans CODE`, `--date-basis attributed`,
  `--translations` (also searches translations held as sibling
  editions and returns the original passage), `--signset`, `--save NAME`
  with `nabu rerun NAME` for saved result sets, and `--tier core|print|all`
  (core by default; the printed books of 1500–1800 form the print tier).
  `--lemma` and `--near` now combine with `--from`, `--to`, `--century`,
  `--date-basis`, `--place`, `--kind`, `--lect` and `--facet`, and
  `--lemma … --sort date` orders hits by date.
- `--json` on `search`, `concord`, `lemma`, `define` and `etym`.
- `nabu show URN --context N` (lines around a passage), `--roots`
  (Lane's entries for a word's root) and `--parallel` (SuttaCentral
  parallels); long upstream-address lists are capped, `--long` shows all.
- `nabu concord` gains `--sort left1|left2|right1|right2|date|source`,
  `--sample N --seed S` and `--out FILE` (CSV or JSON lines, with a
  manifest).
- `nabu define` gains `--root ROOT` (Buckwalter, DMG or Arabic script),
  `--dictionary SLUG`, `--meaning WORD --lang L`, dictionary aliases
  ("L&S", "Monier-Williams"), senses with resolved citations for LSJ and
  Lewis & Short, entries joined from a word's other stages, starred
  reconstructions (`define "*maCa" --lang map`), and `--limit` on the
  dictionary overview.
- `nabu lemma FORM --earliest N`; a form that is not a lemma is named as
  a form of its lemma ("tulit is a form of: fero"); `--lang` lists that
  language only, gold before silver.
- New commands: `nabu cite URN` (plain text, BibTeX, CSL-JSON),
  `nabu entity NAME [--also NAME…]`, `nabu collocates LEMMA --lang CODE`
  (logDice), `nabu keywords --lang CODE --century N --against M` (G2),
  `nabu vocab --by-century`, and a descent tree in `nabu etym`.
- `nabu align` resolves a work by title or identifier
  (`align "Iliad 1.1"`), gains `--collate` and `--renderings LEMMA
  --work ID`, and names the first twelve absent witnesses (`--long` for
  all).
- `nabu list lsj --entries --prefix μην`, `list SOURCE --loans`,
  `list --by-date`; `nabu status` prints one-line totals.
- `nabu char … --as component|sense|cantonese|korean|vietnamese|middle-chinese|old-chinese`;
  sign lookups take `--as` qualifiers; the Han card is compact by
  default, `--long` for all of it.
- `nabu changelog SOURCE` (`--last N`, `--run ID`, `--batch`) prints what
  each sync found: quarantined files, withdrawn documents, held stages.

Running a library:

- `nabu server` — the local web front end (below).
- Long jobs run as tracked runs: `nabu runs` (list, `show ID`, `watch`,
  `start`, `stop`, `price KIND SCOPE`, `roster`, `others`, `reconcile`)
  with a card per run under `local/runs/`; requested jobs are started or
  refused with `nabu yes NAME` / `nabu no NAME`, listed by
  `nabu requests`.
- `nabu backup` (verified, hard-linked generations, seven kept;
  `--status`).
- `nabu reconstruct` moves a library to another machine:
  `backupset --scope X --export DEST`, `receive DEST`, `check`,
  `verify --against M`, `positions`, `--whole`; with no argument it finds
  the export on mounted drives.
- `nabu sync` gains `--allow-whole-index`, `--reanalyze` and `--lock-wait`
  (`NABU_CATALOG_LOCK_WAIT`); `nabu sync --all` exits non-zero when a
  member fails. `nabu index refresh --whole-slice` keeps the old
  whole-slice refresh.
- `nabu lemma-enrich syc` (Classical Syriac lemmas from SEDRA) and
  `nabu lemma-enrich xct` (Classical Tibetan lemmas from ACTib), each
  with `--index-only`.
- `bin/nabu migrate-local` moves the vectors file into `local/` (run once
  after upgrading).
- New rake tasks: `windows:gems`, `scenarios:run`, `trickle:sample[SLUG]`,
  `mcp:parity`, `lects:ladders`, and builder refreshes (`builders:works`,
  `builders:kinds`, `builders:form_tables`, `builders:same_sentence`,
  `builders:passage_strata`, `builders:century_terms`,
  `builders:sign_search`, `builders:tier_runs`).

### The local web front end

`nabu server` opens Nabu Server in the browser, for local installs: it
listens on 127.0.0.1 (port 8790 or a free one; `--port`, `--no-browser`,
`--bind` with `--open-to-network`), its routes are read-only, it fetches
nothing from the network and needs no build step. Eight screens: Search;
Read (the passage centred, paged both ways, with its source, licence,
date, the `nabu cite` text and a panel of parallels, cross-references,
citing dictionary entries and other translators); Dictionary; Sign and
character cards; Concordance (sorting, counts by language, century and
source, paging, saving the shown lines as a file); Descent; Lemma
(attestation by century, spellings, dictionaries, earliest passages);
and Witnesses (verse synopsis, cognates, lemma renderings). Every card
carries a label strip (language and lect, date, kind, place, licence),
and every screen prints the equivalent `nabu` command.

### The assistant tools

- Nineteen tools (fourteen at 1.9.0): new are `nabu_lemma` (rates per
  million by century and stage), `nabu_entity`, `nabu_collocates`,
  `nabu_keywords` and `nabu_list` (documents, authors and works, paged,
  with exact totals).
- `nabu_search` gains `scan`, `count`, `offset`, `total` and `tier`, and
  returns `form_of` and an author per hit.
- `nabu_show` gains `author`, `license`, `upstream`, `works`, `context`,
  the citation text and a `document_url`.
- `nabu_define` gains `root`, `scheme`, `meaning` and `stages`;
  `nabu_concord` the concordance options, counts, a date per row and
  `offset`; `nabu_align` `renderings`.
- Hits and rows name the language, lect, family, branch, kind and place;
  results carry the library state and the equivalent command.
- `tier` named two things: the index tier (core, print, all) and the
  lemma grade (gold, silver). The grade is now `lemma_tier`, as an
  argument of `nabu_collocates`, `nabu_keywords` and `nabu_freq` and as
  the key on silver lemma hits and concordance rows; `tier` given gold or
  silver, and a hit's `tier` key, stay as the old spelling for this
  release only.
- Tool descriptions were cut from 64,243 to 19,253 characters; the full
  text answers `help: true`. Parallels are bounded and say when they
  stop early. The status tool answers in 0.04 s (was 56 s).
- Restart a running `nabu mcp` server after upgrading to get the new
  tools and keys.

### Sources added

397 sources were registered (414 at 1.9.0, 811 now), counted under the
first desk each serves: etymology and dictionaries 83 (many of them
Wiktionary shelves of ancient and reconstructed languages), Germanic 34,
Classical 28, Celtic 25, Epigraphy 25, Romance 23, Indic 22, Biblical 14,
Baltic 13, Slavic 12, Uralic 12 (a new desk), Hebrew 10, Iranian 10,
Egyptian 9, Southeast Asia 9, Americas 8, Arabic 8, Turkic 7, Ethiopic 6,
Hittite 6, Italic 6, Japonic 5, Tibetan 5, Mongolic 4, Syriac 4,
Buddhist 3, Cuneiform 2, Korean 2, Africa 1, Sinitic 1. Among them: the
Epigraphik-Datenbank Clauss/Slaby, the Quran with the Corpus Coranicum's
manuscripts and variant readings, Lane's Arabic–English Lexicon, the
York, Helsinki and Penn–Helsinki corpora of English, the Referenzkorpus
Altdeutsch, Musisque Deoque, the electronic Babylonian Library, the
Cologne Sanskrit dictionaries, Du Cange, Jastrow and the Sefaria
lexicons, and the Welsh Prose manuscripts.

### Fixes

- Filtered searches no longer answer "no matches" when matches exist;
  language aliases resolve (`--lang dan` finds text stored under `da`).
- Composition dates outrank edition years, and were re-checked against
  handbooks.
- Concordance totals and date-window counts are exact; quoted and
  bracketed words are located.
- Text direction follows the script: transliterated Arabic, Hebrew,
  Aramaic and Persian are no longer set right to left.
- Text restored to held sources (Livy 1–30, Sidonius, Diodorus, the Greek
  Anthology, Cicero's letters in English, 70 Māori newspaper pages);
  Livy no longer prints both readings of an editorial choice.
- `nabu clarify` resolves misspelled and transposed titles
  ("Illiad 1.1", "Aenied 1.1").
- Universal Dependencies treebanks keep the translations and original
  readings in their sentence comments, and these are searchable.
- Fetchers retry 502/503/504 and dropped connections; a paced read
  survives one item its upstream cannot serve; a fetch keeps the last
  good copy when an upstream archive arrives empty.
- A sync started during a rebuild refuses in one line; a dictionary
  parse that would withdraw a large share of entries stops and waits.
- Many reader commands answer in seconds where they took tens of seconds
  (lemma with morphology, place cards, `status`, `list --by-date`,
  `etym`, parallels, concordance).
- Windows installs: a fixture name Windows cannot hold, drive-letter
  paths and a 1.9 GB gazetteer read were fixed.

### Install and packaging

- Windows: a Quickstart section, a machine-checked first install
  (Ruby 3.3 and 4.0), and an offline route without rubygems.org — a gems
  zip (`nabu-windows-gems.zip`) attached to each release.
- The demo as a one-file bundle (`nabu-ancient-corpora-<version>.mcpb`)
  for the Claude desktop app, attached to each release; it starts the
  published demo image and needs Docker. The registry listing offers it
  beside the container.
- The demo image publish proves an anonymous pull of both tags before it
  reports success, and fails when the image serves other tools than the
  bundle and the catalogue entry declare.
- The demo's listing texts (the registry entry, the bundle, Docker's
  catalogue file, the agent install guide) describe the tools it serves
  now: lemma profiles, collocates, keywords, frequency lists, browsing and
  the language desk beside search, concordance, dictionaries and
  alignment.

### Migrations

Catalogue migrations 057–077 (061, 063 and 066 are unused numbers) and
history-ledger migrations 016–018 apply at the next write-path open.
The ledger gains library states, backup runs and run findings; the
catalogue gains same-sentence links, works, the date class, place-card
indexes, passage loans, the date census, licence overrides on source
statistics, lemma rollup stages, denominators, token counts and their
asserting source, a passages index, dictionary senses, words per
century, sample strata, frequent-term counts, Han dictionary keys, the
sign search index and the tier table. Most of the new derived tables and
the lemma layers are filled by the next full rebuild; afterwards run
`nabu lemma-enrich lat|syc|xct --index-only`. Run `bin/nabu migrate-local`
once to move the vectors file.
