# Nabu

[![CI](https://github.com/arvicco/nabu/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/arvicco/nabu/actions/workflows/ci.yml) [![DOI](https://img.shields.io/badge/DOI-10.5281%2Fzenodo.21361956-blue.svg)](https://doi.org/10.5281/zenodo.21361956) [![Listed on mcpservers.org](https://mcpservers.org/badge.svg)](https://mcpservers.org/servers/arvicco/nabu) [![arvicco/nabu MCP server](https://glama.ai/mcp/servers/arvicco/nabu/badges/score.svg)](https://glama.ai/mcp/servers/arvicco/nabu)

**A personal, local, license-honest library of the ancient world — that your
AI tools can read.**

Project site: **[arvicco.github.io/nabu](https://arvicco.github.io/nabu)** —
the library, tools, and sources presented in full, without the README
compression.

Nabu pulls the world's openly licensed digital corpora of antiquity — Homer
and the Greek canon, the Latin classics, documentary papyri from Egypt, the
Sanskrit epics, cuneiform tablets, the Bible in fifteen parallel witnesses,
Beowulf — into one library on your own disk. Everything is plain files plus
SQLite: searchable by word or by dictionary lemma, citable to the exact verse
or tablet line, honest about every text's license, and rebuildable from
scratch at any time. And because it ships a read-only [MCP
server](docs/mcp.md), the AI assistants you already use can search, quote,
and cite the whole library — while structurally unable to change a letter
of it.

Named for the Mesopotamian god of scribes, patron of the tablet house and
divine custodian of Ashurbanipal's library. It is not a website and not a
reader app: it is a pipeline plus a database, operated from the command
line, designed to outlive the services it draws from.

As of **2026-11-13** the shelves hold **2,881,554 documents /
131,858,996 passages** in 284 language codes — from proto-cuneiform
tablets of the late 4th millennium BCE to Meiji-era Japanese. The
summer waves built the core: **EEBO-TCP Phase I** brought the
early-modern English print library whole (24.1M passages — the
corpus's second language) under the maintainer's written grant, the
**Old Mandarin desk** arrived as a connected series of rhyme books
(the Guangyun, Wang Renxu's Qieyun, the 'Phags-pa 蒙古字韻, the
中原音韻 of 1324), and the historical slice of the **Open Korean
Historical Corpus** more than doubled the document count in a day
(1,198,779 documents from the Samguk sagi of 1145 through the
Ilseongnok court diaries, each record carrying its own license).
The autumn arc then opened whole regions: the **Southeast Asia
desk** (the DHARMA epigraphic corpora with the first digital Old
Mon text anywhere, the kakawin library, Bagan's Old Burmese — then
1,252 **Balinese palm-leaf lontars** transcribed manuscript-direct,
Jawi-script Malay manuscripts, the Thai Collected Chronicles), the
**Central Asia corridor** (Khotanese, Sogdian, Bactrian, Chagatai,
the Secret History of the Mongols), the **Slavic shelves end to
end** (nine Wikisource cones, the 1488 Prague Bible, the Ipatiev
chronicle), a first **American wing** (colonial Zapotec testaments,
Guaman Poma's chronicle), and **South Asia in force**: the DHARMA
Tamil-country and Deccan epigraphy, Siddham's Gupta pillars, the
printed *South Indian Inscriptions* volumes, Project Madurai's
classical Tamil e-texts at 1.2M lines, the Gurmukhī scriptural
canon at line grain — and **TAMILEX**, whose per-word gold
wordsplit layer (262,093 rows) exists nowhere else for Old Tamil.
November opened the **Greek wave**: the CLLG's freeing of the TLG
E canon landed the library's largest TEI source to date (6,290
works, 1.26M passages — Ancient Greek now stands at 4.8M), with
the *Sources chrétiennes* critical editions beside it.
**OpenITI's Classical Arabic** remains the largest
language at 33.3 million passages, ahead of English (28.8M) and
Literary Chinese (20.7M).
Plus **5,281,593 dictionary entries** across 956 dictionary
shelves and **25.5 million gold lemma annotations** (a further
36.2 million ride an honestly labelled silver tier). (All numbers in this
README are read from the live catalog, never estimated.)

## Quickstart

```
git clone https://github.com/arvicco/nabu && cd nabu
bundle install                 # Ruby 3.3+; deliberately small dependency set
bin/nabu quickstart            # the starter shelf: 4 sources, ~690 MB, minutes — then:
bin/nabu align "MARK 2.3"      # one verse, seven witnesses
bin/nabu search --lemma λέγω   # dictionary-form search: λέγουσι, εἶπας, εἰπεῖν…
bin/nabu define λόγος          # the whole LSJ entry, citations resolved
```

A fresh checkout works with zero configuration. The long form —
prerequisites, honest sizes and timings, growing the library, MCP
registration — is the site's
**[Quickstart](https://arvicco.github.io/nabu/quickstart/)** page
(kept in-repo as [docs/quickstart.md](docs/quickstart.md)).

## Prefer a browser? Nabu Server

Once the library holds something, one command opens it in your web
browser, and everything after that happens there:

```
bin/nabu server
```

It prints two lines and opens the address in your browser (another free
port if 8790 is taken; `--port N` and `--no-browser` choose otherwise):

```
Nabu Server <version> — http://127.0.0.1:8790/
Reads the library; writes only the result sets you save. Stop it with Ctrl-C.
```

At the top of every screen one box takes anything: a word, a reference
(`Iliad 1.1`, `MATT 19:28`, an address), a sign or a code point
(`𒀭`, `U+1202D`, `AN`), a place, a language (`Gothic`, `grc`) or a
source. It opens the screen that answers it — a passage in Read, a
reference held in several witnesses in Witnesses, a sign in Signs, a
place, language or source on its card, a word a dictionary holds in
Dictionary, anything else in Search — and says in one line what it took
the input for, with the other readings as links (μῆνις opens the
Dictionary, with "as a search" and "as a lemma" beside it). When no one
reading can be chosen — `Iliad 1.1`, held in Greek and in two English
translations — it opens none and lists them all. In a terminal the same
decision is the first line of `nabu clarify μῆνις`.

The screens:

- **Search** — words, a phrase in quotes or a prefix, across every text
  held; accents optional; every word must be in the passage, and a hit
  names those beyond the lines it shows; narrow by language, source,
  years or century, place, kind of text and part of the library; search
  every form of a lemma; show the passages, the count, or the count by
  century with the rate per million words; a click on a hit's language,
  date, kind or place label narrows to it.
- **Read** — a passage with the lines around it, its own counterpart
  beside it (the original from a translation, the translation from an
  original, named on the button; a parallel another source states — the
  Tibetan Toh 337 that SuttaCentral names beside the Pāli first sermon —
  offered as a parallel, at the place that source gives), its date,
  source and licence, and a citation with a copy button. A translation
  names its translator and links the other translators' versions of the
  same line (Butler's Iliad beside Murray's). A second panel lists the
  passages that share the passage's wording, its recorded links
  (cross-references, text reuse and the other kinds, each counted) and
  the dictionary entries that cite it, each opening in Read; it says so
  where none is held, or where no link-mining run has read the source.
  A passage of up to forty words is compared at once, a longer one on a
  button, and a long passage is compared on its rarest wording first,
  within ten seconds, saying when it compared only part; the other
  screens keep answering meanwhile. The texts written before the passage
  come first, then those of its own date (Luke and Mark beside Matthew),
  then its later reception; under each, the other places in that text
  sharing the wording, each a link.
- **Dictionary** — a word in every dictionary held, grouped: your word
  first, then the similar words a lookup also reached, each named; inside
  each, the languages, and inside a language the senses, glosses that say
  the same thing merged with the dictionaries that give them and the
  headword each row matched; each language opens to its full entries,
  each citation in an entry a link to the passage. An entry whose
  dictionary numbers its senses (LSJ, Lewis & Short) also lists the
  passages the library holds sense by sense — λόγος "computation,
  reckoning" with Herodotus 3.142, λόγος "talk" with Iliad 15.393 —
  each sense with how many citations it makes and how many the library
  holds, the earliest of those with its date, and its first passages
  oldest first with a snippet; the entry closes with its coverage (the
  citations that missed, by reason). In a terminal the same report is
  `nabu define μῆνις --lang grc --senses`.
- **Signs** — the card of a cuneiform sign, a hieroglyph or a Han
  character, or every Han character a reading names (pinyin, with or
  without the tone; Japanese on and kun); a choice beside the box says
  what the input is read as (any · cuneiform value · sign name or list
  number · hieroglyph · Han character · Han reading · identity · Unicode
  code point or name), and with "any" every reading that answers is
  shown as its own section — "qi" opens the cuneiform sign KIN and the
  Han characters read qi. Signs are searched too — by component (氵青,
  AN, N35), by sense (water) and by the Han readings in Cantonese,
  Korean, Vietnamese, Middle and Old Chinese — each answer one list
  counted and grouped by script. Every other character Unicode encodes
  (Phoenician 𐤀, Georgian ა, runic ᚠ, Ogham ᚁ, Linear B 𐀀…) gets its
  Unicode card: name, script, block, related letters and the passages
  that carry it, also reached by a code point (U+10900) or a Unicode
  name (fehu); where English Wiktionary has a Translingual entry for the
  sign, the card adds the letter's names, value and descent (ᚠ: fehu,
  /f/, from the Etruscan 𐌅 and the Phoenician waw), and the ogham and
  runic cards link the held texts about their letters (In Lebor Ogaim;
  the Old English, Norwegian and Icelandic Rune Poems at the rune's
  stanza, its text and translation shown). Where a held sign list
  has the sign, the card shows what it says, the list named on a sources
  line: a Linear A card its SigLA number, value, logogram name, Linear B
  counterpart and how often SigLA's corpus attests it (typed by number
  too: A301, AB08); an Old Italic letter its Raetic and Lepontic name and
  sound from the two Vienna wikis. The choice stays in
  the address, so an answer can be
  linked; a miss says so plainly and offers the nearest names. Where a
  sign's Unicode name states its number, sound value or traditional name
  (Linear B B008 a, Ugaritic alpa, runic fehu, Old Turkic Orkhon b of the
  front series, Anatolian L. 1 EGO), the card shows it as a field with its
  source; a Han card gives Unihan's English definition of the character
  and adds its dictionary keys from Unihan (Kangxi, Hanyu Da Zidian, Morohashi, Guangyun and Karlgren positions,
  the phonetic series, Cangjie and four-corner codes, Cantonese), and any
  of those keys opens the card or the list it names ("Morohashi 14913",
  "GSR 535").
- **Concordance** — keyword in context, counted by language, century and
  source, ordered by the neighbouring word, paged, the lines saved as a
  file; the words or every form of a lemma, with the Search screen's
  filters, and a line's labels narrowing the lines.
- **Descent** — a word's line of descent drawn as a tree, from the
  reconstructed root down to the word: inherited steps solid, loans
  dashed, each step with the dictionary that states it and the dates of
  each language; the nearest related words beside the line, and the same
  content as a list. One letter typed in (𐤀, A, ᚠ) draws the letter's
  descent across scripts the same way — up to the earliest letter the
  Wiktionary character entries name (Translingual and the held language
  sections), down to the letters derived from
  it, each box opening its sign card, every step with the entry that
  states it in a table beside the drawing.
- **Lemma** — a word's page: how often it is attested century by
  century, as a chart and as a table (per million words, so a bigger
  holding never reads as a commoner word, or as passages), its
  spellings, its earliest attestations with their dates, each opening in
  Read, and the dictionaries that hold it, each opening in Dictionary. A
  form typed in its place (tulit) opens its lemma (fero).
- **Witnesses** — one reference of a work held in several witnesses
  (`MARK 4.14`, a psalm, a poem of the Kokinshū, a chapter) as a synopsis
  table: one row per witness with its language, date and text, the
  witnesses with nothing there counted, not listed; under it the verse's
  cognates (Gothic waurd, Old English word, Latin verbum under
  Proto-Indo-European \*werdʰom) and how every witness renders a word
  across the work (Greek λόγος: Gothic waurd, Slavonic слово, Latin
  verbum and sermo).
- **Places** — a place by its gazetteer name or number: its references,
  kind and periods, and the documents found or written there by source
  and by century (those placed there in another role, a letter's sender
  place or destination, counted with their role), with a link into Search
  kept to the place.
- **People** — every passage naming someone, counted exactly across the
  name's forms (Κροῖσος finds Κροίσου), with the documents naming them most,
  and the person records of that name (`nabu person`): each record's
  names, years, dynasty and own fields, the texts it cites (a held one
  opening in Read) and the catalogue's values naming the person.
- **Languages** — the held languages, filtered as you type, and each
  language's card: family, line of descent, note, holdings, dictionaries
  and its stages with their dates and documents; every language label
  opens it.
- **Holdings** — every source under the map's headings with its counts and
  licence, and each source's card with its documents, each opening in Read;
  from it, the Kinds of text (`nabu kind census`): every class with its
  documents and sources, a class opening its sources and a search of its
  texts.
- **Statistics** — four counts as tables: a lemma's collocates (in the
  same passage, or as word forms within a window, by logDice,
  log-likelihood or mutual information), each opening the passages that
  hold both; the keywords of one part of the library against another (a
  language, century or source, or documents against documents) with G²
  and the log ratio; the frequency list of a language, a source or a
  document, words or lemmas, per million; and a word by century with its
  rate per million words.
- **Sign by sign** — cuneiform transliteration typed in, or a tablet of
  the cuneiform corpora by its address, read token by token through the
  Oracc Sign List: each sign drawn, named (opening its card on Signs) and
  marked certain, ambiguous (every candidate listed), broken or unknown.
- **Vocabulary** — five answers in tabs, each list saved as a file: a
  text's most distinctive lemmas and those it uses once (`nabu vocab`),
  the dated library century by century, or a word across it
  (`nabu vocab --by-century`),
  the passages annotated with a word sense (`nabu sense`), the word runs
  a tradition repeats in a source or a work (`nabu formulas`, up to
  300,000 passages on the page), and your own notes (`nabu note --list`).
- **Saved sets** — the result sets saved with `--save`, each with its
  command, total, library state and citation, run again on today's
  library to show what was added or dropped (`nabu rerun`); a box under
  the command on Search, Concordance and Lemma saves what that command
  prints, by running it with `--save`.

On Search and Concordance the **Language** box takes a code (`lat`) or a
language with its stage (`lat:med`, Medieval Latin): a stage keeps the
passages of that period only, and the counts name it. A word in quotes of
any kind finds the same lines as the bare word; a line whose word cannot
be shown in context is listed apart, never drawn. The concordance says
how many matches it leaves out because their licence keeps them to
private research.

It serves this computer only (127.0.0.1; no other machine can open it),
it never changes the library (the one thing it writes is a result set
you save, in `local/saved-sets/`), and it never shows texts held under a restricted
licence. The pages ask the same tools an AI assistant uses, so both give
the same answers. Under every answer the page shows the `nabu` command
that gives it in a terminal, with a Copy button — a way into the command
line.

![Nabu Server's Read screen: the opening of the Aeneid with its date, upstream, licence and citation](site/assets/img/server/read.png)

Every screen, with more pictures: the site's
**[Nabu Server](https://arvicco.github.io/nabu/server/)** page; ports,
fonts for signs, what is withheld and why, and reporting a fault:
[docs/manual/nabu-server.md](docs/manual/nabu-server.md).

## Run the demo

No clone, no sync: the public `ghcr.io/arvicco/nabu-ancient-corpora:1.9.0` image
(amd64 + arm64) bakes an open demo slice of the library (Greek New
Testament, Hebrew Bible, Latin Vulgate, World English Bible, LSJ and
Lewis & Short — sources and per-source licenses in
`/demo/demo-census.json` inside the image) behind the read-only MCP
server. The full library is a local build (Quickstart above). Every
launcher below pins the released demo tag, never `:latest`.

```
docker run -i --rm ghcr.io/arvicco/nabu-ancient-corpora:1.9.0                         # MCP over stdio
claude mcp add nabu -- docker run -i --rm ghcr.io/arvicco/nabu-ancient-corpora:1.9.0  # Claude Code
docker mcp catalog import https://arvicco.github.io/nabu/docker-mcp-catalog.yaml   # Docker MCP Toolkit
```

(Current Docker MCP Toolkit CLIs replaced `import` with
`docker mcp catalog create nabu --from-legacy-catalog <the same URL>`.)

**Editors, one click** — both need Docker installed locally, and both
start the same `docker run -i --rm ghcr.io/arvicco/nabu-ancient-corpora:1.9.0`:

[![Install in VS Code](https://img.shields.io/badge/VS_Code-Install_Nabu_demo-0098FF?logo=visualstudiocode&logoColor=white)](https://vscode.dev/redirect/mcp/install?name=nabu&config=%7B%22command%22%3A%22docker%22%2C%22args%22%3A%5B%22run%22%2C%22-i%22%2C%22--rm%22%2C%22ghcr.io%2Farvicco%2Fnabu-ancient-corpora%3A1.9.0%22%5D%7D)
[![Add to Cursor](https://img.shields.io/badge/Cursor-Add_Nabu_demo-000000?logo=cursor&logoColor=white)](https://cursor.com/install-mcp?name=nabu&config=eyJjb21tYW5kIjoiZG9ja2VyIiwiYXJncyI6WyJydW4iLCItaSIsIi0tcm0iLCJnaGNyLmlvL2FydmljY28vbmFidS1hbmNpZW50LWNvcnBvcmE6MS45LjAiXX0%3D)

(GitHub strips custom-scheme links, so the badges go through the editors'
https redirects to `vscode:mcp/install?…` and
`cursor://anysphere.cursor-deeplink/mcp/install?…`.)

**Hosted, one click** — the same tagged image as a streamable-HTTP
endpoint at `https://<your-service>/mcp`, on your own account (the
deployer's plan pays; the free tiers suffice, as the demo runs within
512 MB):

[![Deploy to Render](https://render.com/images/deploy-to-render-button.svg)](https://render.com/deploy?repo=https://github.com/arvicco/nabu)
[![Deploy to Koyeb](https://www.koyeb.com/static/images/deploy/button.svg)](https://app.koyeb.com/deploy?type=docker&name=nabu-ancient-corpora&image=ghcr.io/arvicco/nabu-ancient-corpora:1.9.0&instance_type=free&ports=8080;http;/&env[PORT]=8080&command=bin/nabu&args=mcp&args=--http)

- **Render** reads this repository's `render.yaml`, a Blueprint that
  names the prebuilt image by its release tag (nothing is compiled from
  the repository), and pulls that image. **A free Render instance sleeps
  after 15 minutes without traffic, and the first request after that
  waits about a minute while it wakes.**
- **Koyeb** pulls the tagged image directly. **A free Koyeb instance
  scales to zero after an hour without traffic, and the next request
  pays a cold start of a few seconds.**

The HTTP endpoint carries no authentication of its own: put access
control in front of it unless it is meant to be public. Details, and
the plain `bin/nabu mcp --http` mode, are on the site's
[MCP page](https://arvicco.github.io/nabu/mcp/).

## Show me

Real commands, real output, pasted from live runs on 2026-07-11/12 (trims
marked with …).

One verse of Mark across the aligned witnesses — Greek, Latin, Gothic, Old
Church Slavonic, Old English, and more — each with its license label (this
run predates the Sahidic and Bohairic Coptic witnesses that joined
2026-07-13, making fifteen registered):

```
$ bin/nabu align "MARK 2.3"
MARK 2.3 — New Testament (parallel witnesses)
  13 of 13 witnesses attest this ref

greek-nt — The Greek New Testament [grc]   license: nc
  urn:nabu:proiel:greek-nt:6563
    καὶ ἔρχονται φέροντες πρὸς αὐτὸν παραλυτικὸν αἰρόμενον ὑπὸ τεσσάρων.

latin-nt — Jerome's Vulgate [lat]   license: nc
  urn:nabu:proiel:latin-nt:10368
    et venerunt ferentes ad eum paralyticum qui a quattuor portabatur

gothic-nt — The Gothic Bible [got]   license: nc
  urn:nabu:proiel:gothic-nt:37435
    jah qemun at imma usliþan bairandans, hafanana fram fidworim.

marianus — Codex Marianus [chu]   license: nc
  urn:nabu:proiel:marianus:36421
    Ꙇ придѫ къ немоу носѧште ослабленъ жилами. носимъ четꙑрьми.

wscp — West-Saxon Gospels [ang]   license: nc
  urn:nabu:proiel:wscp:102359
    & hi comon anne laman to him berende, þone feower men bæron.

WEB (English) — Mark [eng]   license: open
  urn:nabu:eng-web:mrk:2.3
    Four people came, carrying a paralytic to him.

… (Armenian, SBLGNT, Clementine Vulgate, and the four CCMH OCS witnesses trimmed)
```

Look up the first word of Western literature — with the dictionary's
citations resolved to live passages in your own catalog:

```
$ bin/nabu define μῆνις
μῆνις — A Greek-English Lexicon (Liddell-Scott-Jones) [attribution]  urn:nabu:dict:lsj:n67485
  gloss: wrath

μῆνις, Dor. and Aeol. μᾶν-, ἡ, gen.
A. μήνιος Pl. R. 390e , later μήνιδος Ael. Fr. 80 , … —wrath; from Hom.
downwds. freq. of the wrath of the gods, Il. 5.34 , al., A. Ag. 701 (lyr.),
… but also, generally, of the wrath of Achilles, Il. 1.1 , al. …

resolved citations (in this corpus — nabu show <urn>):
  Il. 1.1 → urn:cts:greekLit:tlg0012.tlg001.perseus-grc2:1.1
  Il. 5.34 → urn:cts:greekLit:tlg0012.tlg001.perseus-grc2:5.34
  A. Ag. 701 → urn:cts:greekLit:tlg0085.tlg005.1st1K-grc1:701
  …
```

Search by dictionary form, not surface string — suppletion and all:

```
$ bin/nabu search --lemma λέγω --limit 3
urn:nabu:proiel:chron:108755 [grc]  λέγω → ῥηθέντος  (lay)
  ὅ περ ἦν καὶ αἴτιον τοῦ μὴ ἐλθεῖν τὸν γενήσαντά με εἰς τὸν Μορέαν μετὰ τοῦ αὐθεντοπούλου κὺρ Θωμᾶ εἰ…
urn:nabu:proiel:chron:121080 [grc]  λέγω → εἶπον, εἰπὲ  (lay)
  Πολλῶν οὖν λόγων δαπανηθέντων, τέλος ἐστάλησαν πρὸς τὸν ἄνθρωπον δύο τῶν κελλιωτῶν καὶ συντρόφων μου…
urn:nabu:proiel:chron:121083 [grc]  λέγω → εἴπω  (lay)
  Ἐγὼ δὲ νὰ ἀκούω παρὰ μὲν τῶν, ὅτι καλή ἐστι, παρὰ δὲ τῶν, ὅτι οὐ καλή, διὰ τὶ νὰ μηδὲν εἴπω·
3 hits (exact lemma match; text is pristine)
```

Pull a random tablet off the cuneiform shelf:

```
$ bin/nabu show --random --source oracc
urn:nabu:oracc:rinap-rinap1:Q003443:1 [akk]
  a-di {KUR}sa-u₂-e KUR-e ša ina {KUR}lab-na-na-ma it-tak-ki-pu-u₂-ni
  document: urn:nabu:oracc:rinap-rinap1:Q003443 — Tiglath-pileser III 30
  source: oracc   license: open   sequence: 0   revision: 1
  provenance:
    2026-07-10  loaded  nabu-loader
```

— a royal inscription of Tiglath-pileser III, "as far as Mount Saue, which
abuts Lebanon."

## Who this is for

- **Classicists.** The Perseus Greek and Latin canons plus First1KGreek —
  2,209 Greek and Latin editions with 872 aligned English translations
  (`show <urn> --parallel` pairs Vergil line by line). TLG-style proximity
  search, lemma-aware:

  ```
  $ bin/nabu search λόγος --near θεός --window 5 --lang grc
  urn:nabu:ddbdp:p.oxy:8:1151:18   ⟪θεοσ⟫ ην ο ⟪λογοσ⟫.          ← a papyrus amulet…
  urn:cts:…:tlg0031.tlg004…:1.1    …και ⟪θεοσ⟫ ην ο ⟪λογοσ⟫.     ← …quoting John 1:1
  ```

- **Biblical scholars.** The New Testament in up to **fifteen registered
  witnesses** (`align "MARK 2.3"` → Greek ×2, Latin ×2, Gothic, Armenian,
  five OCS manuscript editions incl. Assemanianus and both Marianus
  editions side by side, Old English, English, and — live since 2026-07-13
  — Sahidic and Bohairic Coptic), the Old Testament on the Septuagint ↔
  Vulgate ↔ English axis with the Greek/Hebrew Psalm numbering mapped
  honestly (`align "PSA 22.1"` shows WEB's 23.1 labeled).
- **Slavists & textual critics.** The OCS canon complete — Marianus,
  Zographensis, Assemanianus, Savvina kniga, Suprasliensis (folio-line
  cited, hyphen-split words searchable whole) — plus Old East Slavic from
  birchbark to Ruthenian chancery texts, and the ~1000 CE Freising
  Manuscripts in three aligned transcription layers. `align REF --collate`
  turns the aligned witnesses into an apparatus: a word-by-word diff per
  script family, comparing after the search fold (case, accents, final
  sigma) so only real variants show — substitutions, omissions, additions,
  transpositions — each quoted as the witness writes it (the four
  Helsinki-ASCII CCMH codices collated verbatim against each other, since
  their capitals are letters; the Cyrillic Marianus set beside them,
  honestly not collated because the fold cannot bridge the two
  transcription systems).
- **Comparativists.** The reconstruction shelf walks attested words to
  their proto-forms and cognates, with corpus attestation counts:

  ```
  $ bin/nabu etym богъ --lang chu
  богъ [chu] → *bogъ [sla-pro] — gloss: god
  ← *bʰeh₂g- [ine-pro] — gloss: to divide, distribute, allot
    reflexes: [grc] ἔφᾰγον, [sa] भक्ष (bhakṣá), …
  ```

  Pure-ASCII input works (`etym bhewgh`); `--long` expands every reflex.
  And `cognates` crosses that crosswalk with the alignment hub — verses
  where the witnesses use reflexes of the same root, found blind:

  ```
  $ bin/nabu cognates "LUKE 14.34" --langs got,chu
  LUKE 14.34  *sḗh₂l [ine-pro · attribution]
      chu  соль — attested as солъ
      got  salt
  ```

  The whole Gothic × OCS NT yields ~300 such verses across 30 roots in
  under a second (hlaifs ~ хлѣбъ, malan ~ млѣти, menoþs ~ мѣсѧць), each
  hit labeled with its meet shelf — a gem-pro meet for a Slavic word is
  flagged reading matter: likely a borrowing, not common descent.
- **Indologists.** 780 GRETIL editions, 703k passages: Rāmāyaṇa, purāṇas,
  kāvya, dharmaśāstra, the Ṛgveda with Vedic accents preserved; commentary
  layers separately citable (kārikā vs. vṛtti).
- **Papyrologists.** 61k DDbDP documents, and fragment search that reads
  like an edition: type the damaged line brackets and all, and `--fuzzy`
  matches it INSIDE words (trigram index over papyri + ORACC + EDH,
  sub-10 ms):

  ```
  $ bin/nabu search --fuzzy ']ανδρα μοι εν['
  urn:nabu:ddbdp:bgu:6:1470:ctr:6 [grc]
    μαρτυροι. ⟪ανδρα μοι εν⟫νεπε μουσα πολυτρο
  1 hit (fuzzy substring; highlights are diacritic-folded)
  fuzzy index covers: oracc, papyri-ddbdp
  ```

  — BGU 6.1470, a Hellenistic writing exercise breaking off mid-word
  through the Odyssey's opening line (…Μοῦσα πολύτρο[πον). *(Live output
  of 2026-07-13; the EDH inscriptions joined the index's scope later that
  day — it now covers 1.71M passages.)*
- **Epigraphists.** 81,881 Latin inscriptions from the Epigraphic Database
  Heidelberg (CC BY-SA; a preservation snapshot of the archived upstream) —
  81,416 of them dated (2026-07-14 census), with the library's first genre
  facets: `search
  manibus --type epitaph --province Britannia` composes the genre facets
  with the date and place filters, and the stones are in the `--fuzzy` index. Since
  2026-07-17 the epigraphic shelves speak Celtic too: 428 Gaulish
  inscriptions (RIIG, with per-editor readings and French translations)
  and ~500 Irish ogham stones in real Ogham codepoints with aligned
  transliteration layers.
- **Celticists.** The CorPH corpus (ERC ChronHib) brings 7th–10th-century
  Early Irish with gold lemmatization — the Annals of Ulster, Vita
  Columbae, Blathmac, and the Milan/St Gall/Würzburg gloss corpora —
  joined by two Old Irish UD treebanks, the Gaulish and ogham epigraphy
  above, and Old/Middle Irish and Middle Welsh dictionary extracts on the
  reference shelf.
- **Assyriologists.** 21,692 ORACC documents (CC0) across 33 projects —
  12,781 tablets and inscriptions, the complete State Archives of Assyria
  among them, plus 8,911 aligned English translations — with gold
  lemmatization in
  `search --lemma` and the running English translations aligned per line:

  ```
  $ bin/nabu show urn:nabu:oracc:saao-saa01:P224395:o.1-o.3 --parallel
  :o.1  akk  a-na LUGAL EN-ia
  :o.2  akk  ARAD-ka {1}10-ha-ti
  …     eng  To the king, my lord: Your servant Adda-hati. …
  ```

- **Medievalists.** The complete Anglo-Saxon Poetic Records (Beowulf cited
  by its real line numbers: `show urn:nabu:aspr:A4.1:1` → *Hwæt! We
  Gardena in geardagum*), the ISWOC treebank with West-Saxon Mark as an
  alignment-hub witness, and Bosworth-Toller on the dictionary shelf —
  `define aethele --lang ang` finds **æþele** through the æ/þ/ð folding.
- **Germanicists.** All three branches on one desk since 2026-07-22:
  Wulfila's Gothic (gold-lemmatized in PROIEL), the Old English shelves,
  Menotec's seven Old Norwegian treebanks with the Poetic Edda of Codex
  Regius, the *Heliand* parsed to the token, ReM's 355k gold-annotated
  Middle High German manuscript lines (long ſ folded, so `swert` finds
  `ſwert`), and the runestones of Rundata — each inscription with its
  transliteration, Old-West-Norse and runic-Swedish normalisations, and
  English/Swedish translations as `--parallel` lanes.
- **Linguists & digital humanists.** 21.9M gold lemma rows in 45 languages
  (2026-08-31 census) with morphology facets (`search --lemma cyning --morph case=gen --lang
  ang`), distinctive-vocabulary profiles (`vocab urn:nabu:proiel:cic-off` →
  officium, honestas, decorum), and `export --format jsonl` streaming the
  corpus to your own tooling with license filters.
- **AI-tooling builders.** A hand-rolled, dependency-free MCP server over
  stdio (`bin/nabu mcp`, `.mcp.json` ships in-repo) exposes twenty read-only
  tools — search, show, concord, align, define, etym, parallels, cognates,
  links, place, char, signs, clarify, entity, list, language, status — every passage carrying its license class, so a model
  can quote *and* cite responsibly. See [docs/mcp.md](docs/mcp.md).

## What's on the shelves

A representative slice, not the whole registry (151 corpus sources as of
2026-09-02); each row carries the date its counts were read. The full
shelf map with research uses per shelf is
**[docs/library.md](docs/library.md)**. Rows below without a date are the
2026-07-14 census.

| Shelf | What's on it | Size | License |
|---|---|---|---|
| Classical Greek | Perseus: Homer, the tragedians, Herodotus, Plato, Galen… + 650 aligned English translations | 1,418 docs / 394,706 passages | CC BY-SA |
| Post-classical Greek | First1KGreek: Athenaeus, Philo, church fathers, Swete's Septuagint | 1,129 / 256,480 | CC BY-SA |
| Classical Latin | Perseus: Vergil, Ovid, Cicero, Livy, Tacitus… + 181 English translations | 534 / 391,799 | CC BY-SA |
| Documentary papyri | Papyri.info DDbDP: contracts, letters, tax receipts from a millennium of Egypt (Greek, Coptic, Latin, Arabic) | 61,414 / 921,611 | CC BY |
| Latin inscriptions | Epigraphic Database Heidelberg: epitaphs, dedications, milestones from the whole empire — 81,416 dated (2026-07-14 census), genre/province/material facets | 81,881 / 406,306 | CC BY-SA |
| Coptic | Coptic Scriptorium: the complete Sahidic + Bohairic NT, monastic and patristic prose — gold-lemmatized (233k rows) | 482 / 74,169 | CC BY per doc (source class nc) |
| Sanskrit | GRETIL: Rāmāyaṇa, purāṇas, kāvya, śāstra, Ṛgveda with Vedic accents | 780 / 703,068 | CC BY-NC-SA |
| Treebanks | PROIEL, TOROT, UD, ISWOC: gold lemma/morphology/syntax — parallel NT ×5, OCS→Middle Russian, Old English, Old Irish glosses | 80 / 178,278 | mostly CC BY-NC-SA |
| Cuneiform | ORACC ×33 projects: the complete State Archives of Assyria, royal inscriptions, lexical lists, proto-cuneiform — with 8,911 aligned English translations | 21,692 / 385,243 | CC0 |
| Biblical editions | Clementine Vulgate (73 books), SBL Greek NT, WEB English | 184 / 81,372 | PD / CC BY |
| Old English poetry | The complete ASPR: Beowulf, the Exeter Book, Dream of the Rood… | 349 / 30,550 | CC BY-SA |
| Slavic & Slovenian | CCMH OCS gospel codices, the ~1000 CE Freising Manuscripts, goo300k + IMP Early Modern Slovenian (1584–1899), the damaskini Balkan Slavic witnesses (15th–19th c., with English siblings) | 839 / 456,189 | CC BY (Freising BY-ND) |
| Celtic | CorPH Early Irish (gold-lemmatized: Annals of Ulster, the great gloss corpora), RIIG Gaulish inscriptions (with French siblings), the Ogham in 3D stones (real Ogham codepoints + transliteration layers) | 1,387 / 20,318 | CC BY / MIT (ogham `nc` pending clarification) |
| Chinese library | Kanripo classical Chinese + the CBETA Buddhist canon (Taishō + Xuzangjing) — 13.2M `lzh` passages (2026-07-22; the language now totals 18.7M with the Korean hanmun shelves), trad/simp/z-variant spellings folded to one search skeleton | 13.2M passages | mostly CC BY-NC / CC BY |
| Japanese reading desk | Aozora Bunko: the Japanese public-domain library, Meiji core with a classical tail — ruby readings as annotations, kyūjitai reachable via the reform fold (2026-07-22) | 17,195 / 2,991,807 | open (PD grant) |
| Germanic wave | Menotec Old Norwegian treebanks + Poetic Edda, the Old Saxon *Heliand* (HeliPaD), ReM Middle High German (355k gold manuscript lines), Rundata runic inscriptions in five text lanes (2026-07-22) | 31,057 / 409,947 | nc / CC BY / CC BY-SA / odbl |
| Southeast Asia desk | The DHARMA corpora (Old Khmer, Campā, Nusantara, Pyu — with the first digital Old Mon anywhere), the Bagan Old Burmese inscriptions, the kakawin critical editions, the Old Javanese Wordnet (2026-09-02) | 2,985 docs / 130,761 passages + 3,632 entries | CC BY / BY-SA |
| Korean desk | The Veritable Records of Joseon (sillok) in the original hanmun, the Goryeosa family, and since 2026-09-01 the OKHC historical slice: the Samguk sagi (1145), the Ilseongnok, the ITKC munjip mass, the AKS/Kyujanggak/NHM old-literature dbs | 1,198,779 / 3,542,662 (okhc alone) | per-record PD/KOGL/nc (source CC BY-NC 4.0) |
| Reference shelf | LSJ + Lewis & Short + Bosworth-Toller + Monier-Williams + Wiktionary OCS + ten Wiktionary reconstruction/Celtic shelves + the IE-CoR / LIV / de Vaan etymological witnesses + the five StarLing bases (Pokorny, PIET, **Vasmer**, Germanic, Baltic) + three Slovenian historical dictionaries incl. Pleteršnik + the Hebrew/Egyptian/Slovene desks and the Sino-Japanese lexicography (Unihan, KANJIDIC2/JMdict, HDIC, Guangyun) (`nabu define` / `etym`) | 1,310,763 entries / 56 shelves (2026-07-22) | CC BY-SA / CC BY / CC BY-NC-SA / grant |

The registry holds **215 corpus sources + 5 local shelves + 25 feature
modules** (the kind-split census, 2026-10-13 — `sources.yml`
distinguishes what a row IS: a corpus that mints catalog rows, an
owner-authored local memory shelf, or machinery like `osl` (the Oracc
Sign List behind `nabu signs`), `nabu-data` (Nabu's own published
datasets, consumed back) and `pedecerto`/`bridging` that fetches
reference data but mints no documents of its own). All corpus
sources are **wired** — adapter built and first sync verified —
except **KorBa** (the Baroque Polish corpus: adapter ready, the
IJP's download server answering 502 since early October); the
newest arrivals are the October South Asia slice (`tamilex`,
`sii-clean`, `madurai`, `shabados`) and the
SEA/Gujarat Wikisource cones (`ban`/`gu`/`ms`/`th`) — behind them
the **StarLing etymology
bases** (Pokorny, Vasmer, the branch comparative shelves and the
LEXSTAT wordlists), the
**Southeast Asia seven** (the five DHARMA corpora, the Bagan
inscriptions, and the Old Javanese Wordnet — the desk opened whole
in one phase), `okhc` — the historical slice of
the Open Korean Historical Corpus, 1,198,779 documents that more
than doubled the library's document count in a day — after the August wave
(the Old Mandarin rhyme books, the Classical↔Modern Chinese parallel
corpus, the Monlam Tibetan lexicon, DACON's Newar, EEBO-TCP,
the Corpus of Middle English, Menota, and the INT Dutch corpora)
and **the granted sources** (2026-07-31): `cantigas`, the
complete secular Galician-Portuguese lyric (1,682 cantigas at verse
grain under the coordinator's written any-use grant) and `rsti`, the
Ras Shamra Tablet Inventory (5,075 inventory cards with KTU/CTA
concordances, published editions at line grain, under Prosser's NC-SA
grant) — the same day Sefaria's classical midrash (Rabbah + Midrash
Halakhah) joined wave 2 and ACTib became nabu-data's first
re-published source. Before them came the P46 wave's `edr`, `ren`, the Geʿez trio, `wold` and
`clics`, after the Romance wave's `openmgh` (the MGH critical editions),
`digiliblt` (late-antique Latin, silver-annotated) and `bfm` (Old
French), joining `glaux` (~20M-token silver-annotated Ancient Greek)
and `croala` (Croatian Latin) from the day before.
The **Arabic library** landed 2026-07-23: `openiti`'s
owner-fired first sync brought 9,079 Islamicate text versions —
34.6M passages of premodern Arabic and Persian. Before it, the
**Germanic four** (`menotec`, `helipad`, `rem`, `rundata`) joined
2026-07-22 with their owner-verified first syncs, a day after `aozora`
(16,004 public-domain works, 2.98M passages) — the upstream corpora
plus four local shelves (the language
dossiers and source dossiers live, the owner's library shelf holding its
first 20 ingested documents, the notes shelf awaiting its first
annotation). The etymology desk now hears
from three tiers of witnesses: the Wiktionary-derived chains, the
expert-curated trio synced 2026-07-14 — **IE-CoR** (4,981 cognate sets /
26,325 reflex rows, 2,308 loan-flagged), **LIV-LOD** (305 PIE verbal
etymons), **de Vaan's Etymological Dictionary of Latin** (2,860
etymons) — and, since 2026-07-17, the five **StarLing / Tower of Babel
bases** under a written grant: Pokorny's complete IEW (2,222 roots),
Nikolayev's PIE database (3,291 etymologies), **Vasmer's etymological
dictionary of Russian** (18,239 entries), and the Common Germanic and
Baltic databases. The same sync wave landed the **Slovenian historical
dictionary shelf** (Pleteršnik 1894–95, the Svetokriški Baroque lexicon,
and the complete 16th-century word inventory — 139,405 entries), the
**damaskini** Balkan Slavic corpus, and the library's **Celtic axis**:
CorPH's gold-lemmatized Early Irish, the RIIG Gaulish inscriptions, the
Ogham in 3D stones, three attested-Celtic Wiktionary extracts, and two
Old Irish UD treebanks.
A local **language-dossier shelf** holds the library's language curation
as 199 plain-Markdown files (`local/shelves/local-language/` — edit in any
editor, `nabu sync local-language` re-derives the `nabu language` cards),
and a **source-dossier shelf** carries a curated description of every
registered source, served on `nabu list` and gate-checked against the
shelf map by `rake site:check`.
Ranked expansion candidates live in the per-axis surveys (Old English,
Slavic, PIE, …) — private planning material under gitignored
`.docs/surveys/`; their license-checked verdicts land in
[docs/02-sources.md](docs/02-sources.md).
There is also a shelf for your own PDFs, scans and articles
(`local/shelves/local-library/` — manifest-catalogued, `research_private` by
default so nothing you scanned is ever served or redistributed,
page-cited where a text layer exists). `nabu ingest FILE...` is its front
door — and it takes http(s) URLs too, downloading first (redirects
followed) and recording the URL you gave in the manifest's `source_url:`
lane: it copies the file in (never moves your original), derives metadata
candidates mechanically (PDF metadata, filename, sha256), walks you
through confirming them — interactively, AI-assisted (`--assist
script/ingest-assist-claude` prefills the prompts with a model's
suggestion), or scripted (`--yes` plus flags) — then syncs the shelf and
prints the minted urn:

```
bin/nabu ingest ~/scans/vaillant-1950-manuel.pdf --collection slavistics
```

After that the manual is `show`-able by page, searchable where it carries
text, and `links`-wired to the passages its manifest entry names as
`related:`.

## Feature tour

| | |
|---|---|
| `nabu search QUERY` | FTS5 full-text search, bm25-ranked, diacritic-insensitive with per-language folding: `μηνιν` finds `μῆνιν`, `iuvenis`/`juvenis`/`iuuenis` all resolve. Filters: `--lang`, `--license`, `--source SLUG` (one shelf) and `--axis NAME[,NAME…]` (a research desk's shelves — the multi-source generalization of `--source`, e.g. `--axis celtic`), both composing with every other filter, `--lemma`/`--near`/`--fuzzy` included, the footer naming the desk; `--limit`. Date/place axis (163,821 dated/placed documents live — EDH inscriptions 81,416, HGV papyri, ORACC catalogue/regnal dates 21,558, TOROT chronicle annals, Slovene goo300k/IMP, Coptic manuscript dates — so `--century -7` reaches the Assyrian letters): `--from -300 --to -30` scopes by signed historical year (negative = BCE, no year 0), `--century 6` is one century's shorthand, `--place oxyrhynch%` filters provenance — `στρατηγ* --from 101 --to 300 --place oxyrhynch%` finds the Oxyrhynchite strategoi. Genre facets (256,518 rows live from EDH): `--type epitaph --province Britannia --material marble` compose with a text query and all of the above. `--kind CLASS[/SUB]` filters by the ruled cross-corpus document-kind classes (1.7M classified documents): `--kind funerary` finds epitaphs across EDH, EDR, IIP and the rest regardless of each collection's own vocabulary (a head matches its whole family; `--kind legal/contract` narrows; `--kind unmapped`/`unknown` are first-class). Character-structure filters for the Han corpus (kept distinct from text FTS): `--radical N` (KangXi radical, Unihan), `--strokes A-B` (total-stroke range), `--char-component C` (characters containing C — KRADFILE ∪ BabelStone IDS transitive containment) AND together and compose with a text query as character-level filters on Han passages, the footer naming them. `--words` (Tibetan): keep only hits whose matched span aligns with WORD boundaries per the published segmentation model — an accidental syllable run across a word boundary no longer matches. |
| `nabu search QUERY --quality edited,transcribed` | Keep the text by how it came to be. Every source states its text quality — `edited` (an edition, a curated database, an annotated corpus), `transcribed` (keyed by hand), `corrected-ocr`, `machine-read` (read from the scans by a language model), `raw-ocr` (uncorrected OCR or handwriting recognition) or `machine-translated`; a hit or concordance line not edited carries its label, and `show`, `status SOURCE` and `list SOURCE` state each source's. `--quality` keeps the listed qualities, `--min-quality QUALITY` that rung and better (edited > transcribed > corrected-ocr > machine-read > raw-ocr > machine-translated), on `search` (text, lemma, near, scan, count, browse) and `concord`; the tools take `quality` and `min_quality`. |
| `nabu search --lemma FORM` | Dictionary-form search over 21.9M gold lemma rows in 45 languages (2026-08-31 census) — inflections, suppletion and all; hits carry glosses where the reference shelf knows the lemma. Add `--morph case=dat,number=pl` (UD feature vocabulary) to keep only attestations with that morphology, decoded evidence shown per hit — one façade over UD `feats` and PROIEL positional tags. Without `--lemma`, `--morph` with `--lang` or `--source` lists every passage holding a word of that morphology, whatever its lemma (`search --morph case=dat,number=pl --lang got`). Beside gold and the labeled silver shelves, the **equivalence** tier: CEIPoM's scholar-curated Classical-Latin keys on pre-Roman Italy's Oscan/Umbrian/Faliscan passages — `search --lemma precor` reaches the Iguvine Tables' `pesnimu`, every hit tagged `[equivalence]`, never counted as attestation, `--gold-only` excludes. |
| `nabu search --tokens PATTERN` | The token query over the annotated texts, in the bracket notation of CQP and Sketch Engine: one bracket per word, adjacent words of one sentence — `search --tokens '[pos="ADP"] [case="dat" & number="pl"]' --lang got` finds *faura liugnapraufetum*, *bi akranam*. Conditions on `word`, `lemma`, `pos` (UPOS; PROIEL and AGDT tags read as UPOS), `tag` (the treebank's own) and the `--morph` features, joined with `&`, `\|`, `!`; a value with regex characters is a regular expression. Needs `--lang` or `--source`; each line is one match, the matched words marked, with their lemma, part of speech and morphology; `--count` totals matches and passages; a bracket with a plain lemma reads that lemma's passages off the lemma index, any other pattern walks the scope (capped, said when it stops; `--scan` reads all). The keys each treebank family stores: [docs/token-query.md](docs/token-query.md). |
| `nabu search --loans CODE` | The language-contact facet (Coptic Scriptorium today): keep only passages carrying loanwords from a donor language — `search ⲛⲟⲩⲧⲉ --lang cop --loans grc` (131K+ Greek loan tokens tagged), composing with text, `--lemma`, `--fuzzy`, `--near` and every catalog filter. `nabu list coptic-scriptorium --loans` prints the donor-language census; `--loans grc` enumerates the most loan-saturated documents. |
| `nabu search A --near B [--window N]` | Proximity search: keep only hits where `B` is within `N` words of `A` in the same passage (FTS5 NEAR over the folded forms; default 10, `0` = adjacent, order-independent). `λόγος --near θεός` is John 1:1; composes with `--lemma` (the anchor expands to the lemma's attested surface forms first: `--lemma λέγω --near κύριος` finds `τάδε λέγει κύριος`) and `--lang`/`--license`/`--limit`. Both terms marked ⟪so⟫ in the snippet. |
| `nabu search --fuzzy FRAGMENT` | Damaged-text fragment search: substring matching ANYWHERE in a passage, mid-word included — `']μηνιν αει['` works typed straight off the edition (editorial brackets stripped, then the same per-language folding as plain search). Character-trigram index over the DOCUMENTARY shelves only (papyri-ddbdp + oracc + edh, `fuzzy_index: true` in the registry — corpus-wide would cost 15×), candidates verified by real substring match; every render names the indexed scope. The production index is LIVE (1,713,135 passages indexed as of 2026-07-14, EDH aboard). Fragments need ≥3 characters; composes with `--lang`/`--license`/`--limit`/date-place filters; `--long` prints the whole folded passage. For literary half-memories use plain search or `parallels`. |
| `nabu search --annotations QUERY` | Search the DECLARED annotation layers beside the text itself — the editor's standardized spellings (Cantus: `--annotations praesul` finds chants whose manuscript writes *Presul*), margin notes and glosses (the 1584 Dalmatin Bible's loanword notes). Each layer is declared per source with its fold language (the passage's own, or the declared language of an editor's notes); the render names the layer and the covered scope. Declared: standardized/regularized/diplomatic spellings (cantus, ticha, grand-tour, emmo, memis, ninjal-textdb), margin notes and headings (korpus16, statutes-realm, senie, comenius), footnotes and editors' notes (cbeta, sefaria, suda-translations, suttacentral, socinian-letters, corph, litopys, coptic-scriptorium, oshb, osta, the Perseus/First1K/PTA apparatus, the Evans/ECCO prints' marginalia), and reading aids (Aozora ruby readings — `--annotations` in kana finds the kanji-printed passage — Man'yōshū kundoku/kana, NINJAL kanji-kana, Lotsawa House phonetics, the Latin under CorPH and St Gall glosses). |
| `nabu search --gloss-lines QUERY` | Search the TEXT of upstream word glosses, one hit per passage: each passage's token glosses read in order as its interlinear gloss line — `--gloss-lines king` finds every verse, tablet or line with a word glossed *king* (BHSA's Hebrew and Aramaic, achemenet's Akkadian, TLHdig's Hittite as *König*), `"king eternity"` is Daniel 2:4, and a quoted phrase may run across words (`"to the king"`). Each hit names the matching words with their glosses; glosses fold by their own language (`konig` finds *König*), `--lang` names the text's. The word-level view stays `--gloss king`. |
| `nabu search QUERY --save NAME` · `nabu rerun NAME` | Saved result sets: `--save` on `search`, `concord` or `lemma` keeps the query, its filters, the library state and the hit addresses under `local/saved-sets/`; `rerun` runs it on today's library and names the two states, the totals and the addresses added or gone. |
| `nabu show URN` | A passage, a whole document, or a citation range (`urn:…:1.1-1.10`) with license, revision, and full provenance trail. `--parallel` pairs the aligned English translation; `--random` pulls something off the shelf; `--segmented` renders Tibetan text word-split (tsheg delimits syllables, not words — the boundaries come from Nabu's own published segmentation model, `nabu sync nabu-data`). |
| `nabu clarify QUERY` | A half-remembered reference read honestly: a urn or its prefix, a title or its misspelling (`"Aenied 1.1"`), a title with a citation. It says what the input was taken for and the command that answers it, then every other reading with its command; an ambiguous reference resolves to none and lists each. The box at the top of Nabu Server follows the same decision. |
| `nabu cite URN` | A citation of one passage or one whole document: author, urn and title, the content hash and revision of the text, the source's licence and credit line, the upstream address and pinned revision, the Nabu version and the library state — as plain text, BibTeX or CSL-JSON (`--format`). |
| `nabu parallels URN` | Passage-anchored intertext: point at one passage and find where the corpus quotes or echoes it — reception discovery, not translation alignment. Query-time over the FTS index (no new schema): the anchor's 4-word grams are phrase-probed, candidates ranked by shared-gram count weighted by rarity, elision folded across editions (so Matthew 4:4 finds LXX Deuteronomy 8:3). One hit per document (duplicate witnesses grouped, loci counted), the shared phrase shown as evidence; a gold-lemmatized anchor also gets rare-lemma "echoes" (re-inflected allusion). `--long` expands the truncated evidence; `--lang`/`--license`/`--limit` scope. `--batch SCOPE` flips the engine to corpus-wide mining: every anchor of a source slug or urn prefix, hits persisted as `kind=parallel` edges in the links journal (top `--per-anchor` per anchor at `--min-score`+, both named in the summary — no silent caps); reruns supersede, interactive output never persists. |
| `nabu formulas SCOPE` | The oral-formulaic reader's mirror of `parallels`, pointed inward: mine the repeated formulas WITHIN a corpus slice (a source slug or a work/urn prefix) — the same gram machinery, counting instead of probing. Homer's `ὣς ἔφαθ' οἵ δ'` (72×), `τὸν δ' ἀπαμειβόμενος προσέφη πολύμητις Ὀδυσσεύς` (50×); the Old English `saga hwæt ic hatte` riddle refrain, `Beowulf maþelode bearn Ecgþeowes`, `awa to feore`. Ranked by count × length — no stoplist, the ranking is self-filtering (a genuine formula out-recurs any function-word run; measured). `--lang` mines one tradition where a source mixes translations; `--gram-size`, `--min-count`, `--limit`, `--long` (every locus). Zero schema, ~0.2 s per slice. `--batch SCOPE` persists the sweep as `kind=formula` edges: a STAR per formula (hub = its first locus in urn order, one edge to every other locus, the gram riding each edge's detail, the count its score — all-pairs would explode quadratically), top `--max-formulas` by rank; reruns supersede, interactive output never persists. |
| `nabu links URN` | The mined cross-reference graph, read back: every batch-produced edge touching a urn, both directions, grouped by kind (parallel, formula, cognate), counterparts resolved to title/language, each kind's evidence rendered natively (a parallel's score, a formula's `“gram” ×count` pointing at the refrain's hub, a cognate's `ref · root [shelf]` meet), provenance footer citing the producer run (scope, params, code version, date). Edges are urn-keyed in their own journal (`db/links.sqlite3`) so they survive `nabu rebuild` untouched; `show` grows a one-line `linked: N formula, M parallel` footer counting the kinds present when edges exist. `--long` lists every edge per kind. Beneath the edges it prints what the Read screen's panel shows: the dictionary entries citing the passage, and whether a link-mining run has read its source (when none has, an empty list proves nothing). |
| `nabu align REF` | One citation across every witness of a registered work (`config/alignments.yml`) — the parallel NT and the Septuagint ↔ Vulgate OT ship as flagships. A whole-chapter or verse-range query clips at 200 refs by default; `--long` lifts that ceiling and renders every ref. `--collate` diffs the witnesses into a compact apparatus (base reading + per-witness real differences, counted; words compared after the search fold but printed as written) per (language, script) group, with cross-script witnesses rendered undiffed and labelled honestly; `--base LABEL` picks the base; `--orthography` also lists the spelling-only differences. `--renderings LEMMA --work ID` (no REF) reads the whole work: how each witness renders one lemma of the base — `align --renderings λόγος --work nt` gives Gothic *waurd*, Old Church Slavonic *слово*, Latin *verbum* and *sermo* — the lemmas standing in the same verses, each with the verses it shares and a Dice score over verses, from the stored gold lemmas (verse alignment, no word links; `--witness` narrows the versions, `export align --renderings LEMMA` prints the same answer beside its files). |
| `nabu define LEMMA` | Dictionary-shelf lookup — LSJ, Lewis & Short, Bosworth-Toller, Monier-Williams (193,890 entries live: SLP1 transcoded to IAST, so `define amsa` reaches aṃśa/aṃsa, RV./BhP. citations resolving into the GRETIL shelf at verse grain, MW's own Gk./Lat./Goth. cognate notes feeding `etym`), Wiktionary OCS — entry citations resolved to in-catalog passages/documents. The TLS Chinese shelf resolves at SENSE grain: `define 棄` lists where each sense is attested in the classics (189K sense-level attributions), the Kanripo-held texts resolving to page or document urns and coverage growing as the kanseki waves sync. A leading `*` scopes to the seven reconstruction shelves (Proto-Slavic/PIE/Proto-Germanic plus the four intermediates), whose entries list their descendant reflexes; `--long` expands the truncated "not attested here" list in full, grouped by language. Query expansion reads Nabu's own published datasets back: a Sanskrit surface form reaches its DCS gold lemmas, and a Tibetan verb stem reaches its paradigm lemma (ཕྱིན or `phyin` finds འགྲོ — suppletion only the published verb table knows). |
| `nabu etym LEMMA` | The comparativist's walk: an attested lemma (богъ, guþ) → every reconstruction whose Wiktionary descendants name it → one hop up the proto-to-proto chain, each with cognates and corpus attestation counts. Multi-hop closure (PIE \*per- → PBS → \*pьrstъ → chu/orv in one walk) and per-edge "(loan)" flags are live, and so — since their 2026-07-14 first syncs — are the three independent expert-curated witnesses: IE-CoR's cognate sets ride the same walk (`etym срьдьцє` → \*k̑erd- with grc καρδία ~ lat cor ~ got hairto beside kaikki's \*ḱérd-, curated loan events labelling their edges `(loan)`), LIV supplies the PIE verbal roots, and de Vaan's EDL the lat → Proto-Italic → PIE Leiden chains. `--long` expands every truncated cognate list, grouped by language with each code named inline (`[gkm · Medieval Greek]`; compact is the default). |
| `nabu language CODE` | The code desk reference: any language code the library surfaces — corpus tags (`chu`, `san-Latn`) and the 803 Wiktionary etymology codes in `etym`'s cognate lists (`gkm`, `zle-ort`, `zlw-opl`) — explained on one card: name (from the derived names census, filled at the owner's 2026-07-14 wiktionary resyncs), family, curated historical context (file-backed since P19-1: one Markdown dossier per code under `local/shelves/local-language/`, 199 live — edit in any editor, `nabu sync local-language` re-derives the card), and live holdings (documents/passages, gold-lemma rows, dictionary shelves, etymology edges; zero fields suppressed). An unknown code misses honestly with a family hint. `--list` prints the held languages plus the nabu-lects registry extension (every anchor's minted stage/variety ids — `grc:koi`, `ave:old` — the vocabulary `--lect` and the postures accept); `--long` adds per-source counts and the upstream-code edge split. |
| `nabu info QUERY` | The dossier front door: one command answering "what is this?" across the three desk namespaces, dispatching to the existing cards byte-identically — a single character or Gardiner-style sign code → the `char` card; a known language code or lect id → the `language` card; a script tag or name (`glag` / `Glagolitic`) → the curated script dossier (the same hand-written context published as nabu-data's `mul/script-dossiers`), with the registry's scripts-table row beneath. A sign code outside the Gardiner shape that the held JSesh data names (`US1Z100EXT`, `Aa13VARA`, `nTrw`) also reaches the `char` card, after the language and script rungs — so `nn` stays Norwegian Nynorsk. Earlier rungs win, shadowed readings are footnoted, and anything else misses honestly naming all three namespaces. |
| `nabu axis [NAME]` | The research-axis desk reference (config/axes.yml) in the `nabu language` mold: bare, every desk with its persona one-liner; `nabu axis celtic`, one desk's full card — persona verbatim, membership rationale, every member source with its enablement and live holdings (documents/passages, entries, languages, license mix; a member holding nothing says so), the aggregate gold-lemma coverage across the desk's held languages, and the shipped affordances (`list --axis NAME`, `sync NAME`). An unknown axis misses naming the known set. |
| `nabu char CHAR` | The character desk card: one Han character composed from every shelf the library holds — the join no dictionary site offers. Header (glyph · total strokes · KangXi radical number+name, from Unihan) → Unihan's English definition → IDS decomposition with each component's follow-up commands (BabelStone IDS) → the component index (KRADFILE) → variants (trad/simp/z-variant, Unihan) → readings (kun/on + meanings from KANJIDIC2; Mandarin/Korean/Vietnamese from Unihan) → pedagogy (Jōyō grade · JLPT · frequency) → desk-reference codes (Unicode always; four-corner/SKIP/JIS/dic where KANJIDIC2 holds them) → **the diachronic column no online dictionary carries** (Baxter-Sagart Old Chinese · Qieyun Middle Chinese · the Heian hanzi dictionaries · TLS senses with classical attestation counts) → corpus attestation → the `search CHAR*` follow-ups. Matches Jisho field-for-field where a shelf backs it, exceeds it diachronically, and **never renders an unbacked field** (absent, not "—"). **Every other encoded character** gets the Unicode card from the character database (`nabu sync ucd`): name, category, script and the other scripts that use it, block, the Unicode version that encoded it, decomposition, the code charts' notes and cross-references, direction for right-to-left letters, related signs (case pairs and the same letter's other forms: ა ↔ Ა ↔ Ⴀ ↔ ⴀ) and the held passages carrying it by language — reached by the glyph, a code point (`nabu char U+10900`) or a Unicode name, whole or by its words (`nabu char fehu`, `--as unicode-name`). The card adds the sign's Translingual entry of English Wiktionary where one is held (`wiktionary-mul`: the letter's names, value and descent) and the held texts about its script (In Lebor Ogaim for ogham; the Old English, Norwegian and Icelandic Rune Poems, at the rune's stanza with its text and translation) and what the held sign lists say of it — SigLA's number, value, Linear B counterpart and corpus count for a Linear A sign (also typed by number: `nabu char A301`), the Raetic and Lepontic character pages for an Old Italic letter — on a sources line naming each list. **Signs are searched as well as looked up**, from the precompiled sign index: `--as component` (every Han character, cuneiform compound or hieroglyph containing all the components given — `氵青`, `AN`, `N35`), `--as sense` (every sign one of whose glosses says `water`, across cuneiform, hieroglyphs and Han) and `--as cantonese` · `korean` · `vietnamese` · `middle-chinese` · `old-chinese` (every Han character read so) — each answer one list, counted and grouped by script. `--descent` gives a letter's descent across scripts (`nabu char 𐤀 --descent`): the chain up to the earliest letter the held English Wiktionary character entries name (Translingual and every held language section: Phoenician, Ancient Greek, Gothic, Classical Syriac …) and the tree down, by script, each step with the entry it was read from (its Descendants list or the wording of its etymology) — what the cited entry says, not a ruling. |
| `nabu signs URN\|TEXT` | The cuneiform sign desk: ATF transliteration — a passage/document urn from the ATF shelves (cdli/oracc/ebl/etcsl) or raw pasted text — resolved token by token through the local Oracc Sign List (`nabu sync osl`) into sign identities: value → sign name → Unicode codepoint(s)/glyph. C-ATF ASCII folds (sz→š, s,→ṣ, u2→u₂) and the ETCSL romanization (c→š, j→ŋ; auto for etcsl urns, `--dialect etcsl` for raw text). One honest status per token — deterministic · qualified · ambiguous (**all** candidates listed) · no-codepoint (sign real, honestly unencoded) · broken · unknown (not in the OSL, said plainly); determinatives unbraced and marked; absent data absent, never "—". `--json` emits the frozen machine contract the MCP `nabu_signs` tool serves identically — the downstream boundary: **the sign list adds identity, not curriculum**. |
| `nabu cognates TARGET` | Cognates in parallel: verses of an alignment work where witnesses in ≥2 languages use reflexes of the same reconstruction root — the hub × crosswalk join (`cognates nt --langs got,chu` → salt~соль at \*sḗh₂l, hlaifs~хлѣбъ at \*hlaibaz, ~300 verses / 30 roots in under a second). TARGET is a work id, verse, chapter, or book; every hit names its meet SHELF (a gem-pro meet for a Slavic word reads as a borrowing); corpus-common words suppressed with an honest count (`--all` lifts); `--long` lifts the 200-hit cap and expands detail. `--batch WORK` persists the whole-work map as `kind=cognate` edges between the cross-language witness passages of each meet, the meet itself (`ref · root [shelf]`) riding each edge's detail; reruns supersede, interactive output never persists. |
| `nabu concord QUERY` | Classic KWIC concordance: keyword column-aligned in pristine text, corpus order — for scanning usage, not relevance. |
| `nabu kind census` | The document-kind axis (the fourth axis beside dates, places, and lects): what KIND of document is each text — funerary, administrative, legal, letter, divination, historiography… Thirteen collections' own genre vocabularies (sepulcralis / epitaph / funerary / Inscription funéraire) fold onto ~26 ruled cross-corpus classes, multi-label (an ode to a ruler is poetry AND royal), every upstream label preserved verbatim. `census` shows the class board with document/source spread, the honesty buckets (`unknown` = upstream's own "cannot determine"; `unmapped` = values awaiting a fold rule — `--unmapped` lists them per source), and the unclassified remainder. Filter with `search --kind`; a document's classes render on its `show` card. |
| `nabu vocab URN` | Lemma-frequency profile of a document, range, or passage against the gold-lemma corpus: total tokens, distinct lemmas, the most distinctive vocabulary (log-odds vs corpus — Caesar surfaces *legio*/*proelium*, Cicero's *De officiis* surfaces *officium*/*honestas*), and the in-document hapax legomena. A text lemmatized only by an automatic layer (the Derge Kangyur, the Pali canon) profiles per passage against the same language and says so; a document with no lemmas at all says so and names the annotated languages. `--long` lists every hapax (and every gold-bearing language) in full, escaping the `--limit` display cap. `--by-century` switches to diachronic mode: the shape of the dated corpus over time, or — with a text query — a word plotted across the centuries (`vocab --by-century 'στρατηγ*' --lang grc` peaks in the 2nd c. CE), bucketed by earliest year and honest about ranges that span more than one: a range over two centuries, and a fragment collection or doubtful work the TLG canon dates only by its author's era, is counted in no century but in a row of its own, "not placed in a century". |
| `nabu collocates LEMMA --lang CODE` | The strongest collocates of a lemma, ranked by logDice (14 + log2(2·f_xy/(f_x+f_y)), Rychlý 2008): the lemmas found in the same passage with it, each with its passages together and its own passages. Together means the same passage, not a window of words, and the answer says so; a passage of more than 80 lemmas (a chapter, a page) is left out, its count said; a lemma in more than 10,000 passages is read through an evenly spread sample, also said. `--with LEMMA` lists the passages holding both, with their exact number; `--tier gold|silver`, `--min N`, `--limit N`. `--window N` (or `--left`/`--right`) counts a collocate only within N words; `--words` reads word forms as search folds them, in a window of five words, with `--measure logdice|ll|mi`, narrowed by `--source`, a date window and `--tier core|print|all` — totals estimated from a seeded sample and marked, `--exact` counts them; the answer comes within the reader's time budget and says when it is partial. `--json` prints the tool's record. The assistant reads it as `nabu_collocates`. |
| `nabu keywords --lang CODE [--century N] [--source SLUG] --against N` | Keywords of one subcorpus against another: the lemmas commoner in A than in B, ranked by log-likelihood G² (Dunning 1993) with the log ratio (Hardie 2014) beside it, among the lemmas that reach a log-ratio floor (twice as frequent, `--min-ratio`) and `--min` attestations, compared like for like by lemmatizing source (B's rates re-weighted to A's mix) and with closed-class words left out (one-letter lemmas; Latin prepositions, conjunctions, pronouns… by LiLa part of speech; `--all-words` keeps them) — every rule printed under the list. A and B are a language narrowed by century and source; B is named by `--against N` (a century), `--against-lang CODE` and `--against-source SLUG` — fourth-century BCE Greek against second-century CE (`--lang grc --century -4 --against 2`), Old against Middle High German (`--lang goh --against-lang gmh`). Read from the precompiled lemma rollup; counted per passage until the lemma index carries running-word counts, and said so. `--of URN … --against-of URN …` sets documents against documents; a document with no lemma layer is read in a lemmatized edition of the same book the alignment registry holds, named in the answer. `--json` prints the tool's record. The assistant reads it as `nabu_keywords`. |
| `nabu freq [URN] [--lang CODE] [--source SLUG] [--lemma]` | A frequency list: the commonest word forms (as search folds them) or lemmas (`--lemma`) of a language, a source or one document, each with its count and rate per million. Word forms are exact for a document or a scope of up to 4,000 passages, else counted in a seeded sample, said with its size and seed; lemmas are exact, a language's from the prepared lemma rollup (`--century`, `--source`), a document's from its passages. `--tier`, `--limit`, `--json`. The assistant reads it as `nabu_freq`. |
| `nabu lemma FORM [--lang CODE]` | A lemma's attestation profile from the precompiled lemma rollup: first and last attested century, each with its date basis (artifact, composition or the author's lifetime), a per-century table and sparkline with gold (verified annotation) and silver (automatic lemmatization) kept apart, undated attestations listed last; beside each century, and again per language stage (the attesting document's lect stage), the rate per million lemmatized words of that language, century and grade with its denominator, and the basis stated (a word is one lemma attestation — one distinct lemma in one passage — and the share of words in dated documents); the top sources, and the dictionary shelves carrying the form. A document counts at the midpoint of its date envelope. Companions on the language desk: `nabu language CODE --curve` (documents + passages per century) and `nabu language --mixing` (the multilingualism census — documents by passage-language inventory size, the commonest mixed inventories, and per source whether mixing runs in blocks or interleaves). All three read only precompiled rollups, rebuilt with the library and by `rake builders:refresh`. |
| `nabu entity NAME [--also NAME…]` | Every passage that names someone, across the name's forms, counted exactly — from the names editions mark in their text, the token-grain proper nouns of the cuneiform corpora and the person indexes' attested texts; a passage found two ways counts once. |
| `nabu person NAME\|REF` | A person card from the derived person index — CBDB, EDH's inscription persons, DPRR's Roman Republican elite, PNA's Neo-Assyrian persons, Syriaca.org's authors and saints and more — by authority reference (`dprr:1`, `pna:Bēl-ibni_18`) or by name. |
| `nabu sense [TERM]` | Passages by the word sense their tokens are annotated with (the Digital Corpus of Sanskrit's sense ids): a sense id or name, `--gloss` for a substring of the gloss; bare, the census of senses per source. |
| `nabu place NAME\|ID` | One ancient place from the local Pleiades gazetteer (a Pleiades id, a namespaced ref such as `tm:2810`, or an exact title) with every source's holdings at that place, counted over the ids upstream asserts — never a fuzzy geo-match. |
| `nabu export --format plain\|jsonl` | Stream the corpus out, with `--lang`/`--license`/`--source`/`--axis NAME[,NAME…]` filters (`--axis` is the multi-source generalization of `--source` — a whole research desk's shelves) — the longevity-hedge exit formats. |
| `nabu ingest FILE-or-URL...` | The intake front door for your own material: copies a PDF/scan/article into the local-library shelf (`research_private` by default — never served or redistributed) — or downloads an http(s) URL first, recording it in the manifest — derives metadata candidates mechanically, confirms them interactively / AI-assisted (`--assist CMD`) / scripted (`--yes`), then syncs and prints the minted urn. `--shelf language CODE` scaffolds a language dossier, `--shelf source SLUG` a source dossier. |
| `nabu note URN [TEXT]` | Owner annotations — scholia of one's own — on any urn the corpus knows (documents, passages, ranges, dictionary entries), resolution-checked before any write, stored as plain YAML on the local-notes shelf. Bare `nabu note URN` reads back what you said; `--list` enumerates; `--force` records a deliberately dangling note on planned material. Notes render on `show`/`define`/`links` and are served over MCP with their target's withholding rules. |
| `nabu enable AXIS\|SOURCE...` | The first-time step before `sync`: adds sources and/or whole desks to `local/config/profile.yml`, this box's enablement config — enablement governs what `sync`/`sync --all` acquires and the default row set of `list`/`status`/`health` (query commands always see everything held). Grant-gated sources prompt for the recorded acknowledgment (`--grant-acknowledged` for scripted use). Browse the menu first with `status --disabled` / `list --disabled` — the complement view: only the rows `enable` would add (`--all` is everything). |
| `nabu sync SLUG` / `sync --all` | Fetch and load a source (git, zip, or single-file HTTP — or re-scan a local shelf); idempotent, non-destructive, every run recorded. The name resolves slug-first-then-axis: `sync celtic` (or `--axis a,b`) expands a research axis to its enabled members, grouped, and names any unwired members on one skip line — feature modules on their own `skipped (module — sync directly)` line — (an axis is not an explicit request, so an unwired member is skipped where an explicit `sync SLUG` would sync it anyway). |
| `nabu list [SOURCE]` | The what-is-held view (`status` is the sync-state view): bare, a content census — one line per shelf with document/passage/entry counts, languages, the effective license-class mix, withdrawn/retired counts when nonzero. With a SOURCE, one shelf's card (identity, credit line, counts, per-language breakdown, dictionaries, date-axis coverage, facet and collection summaries). `--documents` / `--entries` / `--collections` enumerate (default `--limit 50`, `0` = all, honest "… N more" tail), with `--lang`/`--license`/`--withdrawn`/`--from`/`--to`/`--century` filters on documents and `--prefix` folded headword-prefix filtering on entries (`bh` finds `*bʰer-`). `--axis` groups the census under the research axes (the owner's desks) — bare, every axis in ratified order with its persona line; `--axis slavic` or `--axis a,b` selects some — a source appearing under each axis it serves. |
| `nabu status` / `health` / `verify` | Per-source counts and run history, each row carrying an `up=` upstream-drift column (`up=ok(2d)` / `up=BEHIND(2d)` / `up=stale(30d)` / `up=?(never)` / `up=?(re-probe)` when a cached verdict predates the last sync / `up=frozen`) so an update is an informed decision — `nabu status --remote` probes upstreams inline and refreshes it in one command; local trend + upstream drift checks; full bitrot/tamper re-verification of every canonical file. `health` also runs the mechanical postcondition invariants (P18-7): failed-run/partial-load surfacing, flag-vs-artifact and synced-vs-populated mismatches, pending migrations, and quarantine counts as a DELTA against an audited baseline — plus an optional `sync --review CMD` AI-review hook, off by default. Its default view prints findings only (ok rows and by-design notes fold into one rollup; `nabu health --all` shows every row). |
| `nabu server` | Nabu Server, the local web front end: a screen for each reader task, read-only, on this computer only ([above](#prefer-a-browser-nabu-server); manual in [docs/manual/nabu-server.md](docs/manual/nabu-server.md)). |
| `nabu mcp` | The read-only MCP server for Claude Code/Desktop and any MCP client; its tools, recipes and the user-perspective walkthroughs are in [docs/mcp.md](docs/mcp.md). |

Two more tastes. Facing translation, span-grouped, honest when the English
is coarser than the Greek:

```
$ bin/nabu show urn:cts:greekLit:tlg0012.tlg001.perseus-grc2:1.1-1.5 --parallel
urn:cts:greekLit:tlg0012.tlg001.perseus-grc2 — Iliad [grc]
  parallel: urn:cts:greekLit:tlg0012.tlg001.perseus-eng4 — Iliad [eng]
  aligned by citation: 0 paired, 1 block covering 5 lines, 0 grc only, 0 eng only
  :1.1
    grc  μῆνιν ἄειδε θεὰ Πηληϊάδεω Ἀχιλῆος
  :1.2
    grc  οὐλομένην, ἣ μυρίʼ Ἀχαιοῖς ἄλγεʼ ἔθηκε,
  …
  eng [:1.1 — covers :1.1–:1.39; range shows :1.1–:1.5]
    Sing, O goddess, the anger [mênis] of Achilles son of Peleus, that brought
    countless ills upon the Achaeans. …
```

And the concordance, here on Caesar's *virtus*:

```
$ bin/nabu concord --lemma virtus --width 30
…vetii quoque reliquos Gallos virtute praecedunt, quod fere cotidi…  urn:nabu:proiel:caes-gal:52552 [lat]
…i populi Romani et pristinae virtutis Helvetiorum.                   urn:nabu:proiel:caes-gal:52635 [lat]
…b eam rem aut suae magnopere virtuti tribueret aut ipsos despicer…  urn:nabu:proiel:caes-gal:52636 [lat]
…que suis didicisse, ut magis virtute contenderent quam dolo aut i…  urn:nabu:proiel:caes-gal:52637 [lat]
…
```

## Your collection cannot rot

Upstream projects restructure, lose funding, and disappear. Nabu is built
on the assumption that the library must outlive its sources:

- **Canonical vs. derived.** Upstream text lives as plain files in a
  git-tracked canonical layer — the permanent asset. All SQLite is derived
  and rebuildable: `nabu rebuild` regenerates the entire catalog from
  canonical data, proven byte-identical by test.
- **The attic.** Fetch is non-destructive: files an upstream deletes are
  copied to `canonical/<source>/.attic/` *before* the merge and stay live,
  searchable, and exportable — honestly labeled "retired upstream", keeping
  the license they were fetched under. A mass-deletion breaker aborts any
  sync that would withdraw more than 20% of a source.
- **The ledger.** Run history, license baselines, and revision records live
  in `local/history.sqlite3` — the instance ledger no rebuild touches,
  preserved by backup as part of `local/` (the P71 three-folder contract).
- **Backup with a drill.** `nabu backup` rsyncs the three permanent
  folders (`canonical/` + `config/` + `local/`) — plus the derived dbs as
  a convenience — to a mounted external volume; `rake ops:drill` proves
  it (backup → fresh-root restore → rebuild → verify → RESTORABLE), and
  `rake ops:drill_pure` proves the derivability law itself: restore the
  three folders ONLY and re-derive every database from scratch.
- **Standing verification.** `nabu verify` re-parses every canonical file
  (attic included) and compares content hashes against the catalog;
  `nabu health` watches run-history trends and probes upstreams for drift.
  Every sync prints a discovery-accounting line (`selected ·
  skipped-by-rule · unrecognized`), so silent ingestion gaps are
  structurally visible.
- **A proportional, supervised index.** Online index writes stay
  proportional to what changed (a suite invariant times the stages and
  fails a build whose cost follows source size); rewrites past a row
  budget become atomic shadow swaps, and the substring-search lanes live
  in their own database files rebuilt by build-and-rename, so a crashed
  build leaves the old index serving. Corpus-scale work (stale-aggregate
  recomputes, merge-debt consolidation, structural gauges) belongs to one
  command, `nabu index maintain`. Rebuild runs record their own start and
  completion — `nabu status` and `nabu index doctor` call out a run that
  never finished — and every index writer runs under a forked watcher
  that narrates engine stalls from outside the process.
- **Boring storage.** Files, git, SQLite. Restorable from an rsync with
  zero services.

Nothing is ever hard-deleted: withdraw, revise, journal.

## Status — honest

This is a **young, personal, early-development project** — built for one
scholar's research needs first and shared because the approach may be
useful to others.

- Developed and tested on macOS (Apple Silicon), Ruby 3.3+. Nothing is
  known to be Mac-specific except the ops templates (launchd), but no other
  platform is exercised.
- Versioned releases begin at **v1.0.0** (cut at the Phase-19 gate;
  citation metadata ships in [CITATION.cff](CITATION.cff)); there is no
  gem and CLI flags may still change between releases. GitHub Actions CI
  runs the full suite plus rubocop (`rake test` + `rake lint`,
  network-blocked, fast) on every push and pull request — the badge up
  top is the contract.
- Corpus numbers above are a snapshot of one live install, dated where they
  appear.
- The enrichment layer of the original vision (embeddings/semantic search,
  machine glossing) is designed but not built — see
  [docs/01-concept.md](docs/01-concept.md) for where this is headed.
  Ad-hoc ingestion of your own material shipped as `nabu ingest`
  (Phase 19); OCR/HTR for image-only scans still waits on local inference
  hardware.
- Expect rough edges; expect the docs to be more honest than polished.

## The project family

Nabu has three public siblings:

- **[nabu-data](https://github.com/arvicco/nabu-data)** — the datasets
  Nabu itself publishes: form→lemma tables, orthography and script folds,
  metrical scansions, the Tibetan segmentation layer, the cuneiform
  value→sign table, the curated language and script dossiers, the corpus
  layers (stages, dates, places, signs), and the re-publications (the
  ACTib anchor layer, the complete secular Galician-Portuguese lyric) —
  twenty-three datasets as
  plain CSV with Frictionless Data Package manifests (CC BY 4.0, stated
  share-alike carve-outs), each carrying its full derivation provenance
  down to the input corpus shas, archived with a version DOI under
  concept [10.5281/zenodo.21757475](https://doi.org/10.5281/zenodo.21757475).
  The loop runs both ways: Nabu re-ingests its own publication as an
  ordinary source (`nabu sync nabu-data`), so the Sanskrit lookup lane,
  the Tibetan verb lane, and Tibetan word segmentation are all served
  from the published files.
- **[nabu-lects](https://arvicco.github.io/nabu-lects)** — the lect
  registry ([repository](https://github.com/arvicco/nabu-lects), CC BY
  4.0, pre-1.0): language varieties as genealogical anchor × historical
  stage × variety × orthography, with a universal mapping from standard
  codes onto them. Born from this library's holdings, universal by
  construction; Nabu consumes it (`nabu sync nabu-lects`) for the stage
  ladders on `nabu language` cards, `search --lect`, and registry-keyed
  reconstruction display (docs/languages.md, "The lect layer").
- **[Edubba](https://arvicco.github.io/nabu-edubba)** — the scribal
  school: a downstream teaching project built on Nabu's library, named
  for the Sumerian é-dub-ba-a, the "tablet house". Where Nabu curates
  the texts, Edubba teaches the scripts; its reading panels consume
  Nabu's MCP and sign-list surfaces. The boundary is deliberate: the
  library adds identity, not curriculum.

## Documentation

| Doc | One line |
|---|---|
| [docs/quickstart.md](docs/quickstart.md) | Zero to first search, copy-pasteable, honest about sizes and timings. |
| [docs/library.md](docs/library.md) | The shelf map: every corpus with contents, counts, licenses, and research uses. |
| [docs/axes.md](docs/axes.md) | the research axes: the twenty-four scholarly desks, their personas, and which sources each tags. |
| [docs/01-concept.md](docs/01-concept.md) | The vision: what Nabu is, workflows, principles, what success looks like. |
| [docs/mcp.md](docs/mcp.md) | The MCP server: its read-only tools, registration recipes, quoting etiquette. |
| [docs/conventions.md](docs/conventions.md) | Field notes for working with ancient-text corpora (Unicode/NFC, citations, editions, licensing) — start here if you're new to the domain. |
| [docs/architecture.md](docs/architecture.md) | The design: layer model, adapter contract, store schema, retention machinery. |
| [docs/02-sources.md](docs/02-sources.md) | The source inventory: every corpus scouted, scored, and license-checked. |
| [docs/03-unlockable-sources.md](docs/03-unlockable-sources.md) | Sources not ingestible today, with concrete unlock paths. |
| [docs/ops.md](docs/ops.md) | The runbook: maintenance cadence, launchd templates, what to do when a check goes red. |
| [docs/maintenance-and-extension.md](docs/maintenance-and-extension.md) | How this stays alive across years of intermittent attention — leads with the **where-truth-lives map**: which surface is authoritative for every aspect, and what merely projects it. |

## How this is built

Nabu is developed by a model-tiered autonomous agent loop — work packets
executed by Claude models under TDD ground rules, with owner-approved phase
gates — documented in [docs/dev-loop.md](docs/dev-loop.md). This README is
refreshed at every gate to reflect what actually works.

```
bundle exec rake test    # full suite (network-blocked by WebMock; fast)
bundle exec rake lint    # rubocop
bin/nabu --help
```

Contributions: the project is early and personal; issues and conversation
are welcome, but expect the backlog to be driven by the owner's research
needs. The house rules for outside contributors — TDD, fixture discipline,
the DCO sign-off — and the issue templates for requesting sources and
features or reporting a wrong reading are in
[CONTRIBUTING.md](CONTRIBUTING.md); if you want to add a source,
`CLAUDE.md` and
[docs/maintenance-and-extension.md](docs/maintenance-and-extension.md)
describe the adapter checklist end to end.

## License

- **Code:** [MIT](LICENSE).
- **Content:** every ingested text keeps its upstream license, recorded
  per document as data (`open` / `attribution` / `nc`), and every surface —
  search hits, exports, MCP responses — carries the label. Roughly 99% of
  documents are public-domain or attribution-class; the `nc` shelves
  (GRETIL, most treebanks) are for non-commercial research use and are
  never redistributed by the tooling. Per-source terms:
  [docs/02-sources.md](docs/02-sources.md).
