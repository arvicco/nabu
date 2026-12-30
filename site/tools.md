---
title: Tools
permalink: /tools/
description: >-
  The instruments of the Nabu library, organized by scholarly task:
  word search, lemma and semantic search, citation, alignment,
  lexicography, etymology, intertext — and the same capabilities in
  conversation through the built-in MCP server.
---

{% assign census = site.data.census -%}
Nabu is operated from the command line (`bin/nabu`), and what the
command line does for a reader a connected AI assistant does in
conversation through the built-in read-only MCP server
([Ask your model](#ask-your-model)). One row per task; each example was
run on the live library on 25 December 2026 and answered as described.
The house terms the table uses, a word's [lemma]({{ '/glossary/' | relative_url }}#lemma), a passage's
[URN]({{ '/glossary/' | relative_url }}#urn), a [witness]({{ '/glossary/' | relative_url }}#witness) of a text and a research
[desk]({{ '/glossary/' | relative_url }}#desk), are explained in the [Glossary]({{ '/glossary/' | relative_url }}).

| Task | Command | Assistant tool | Example |
|---|---|---|---|
| Find a word or phrase | `nabu search QUERY` | `nabu_search` | `nabu search μηνιν --lang grc` — unaccented, it finds μῆνιν ἄειδε |
| Count the matches exactly | `nabu search QUERY --count` | `nabu_search` | `nabu search manibus --lang lat --count` — every match counted, never sampled |
| Find every form of a word | `nabu search --lemma FORM` | `nabu_search` | `nabu search --lemma λέγω` — εἰπεῖν and εἶπε under λέγω |
| See a word in context | `nabu concord QUERY` · in the browser, Nabu Server → Concordance (`#concord`) | `nabu_concord` | `nabu concord virtutem --source perseus-latin` — keyword-in-context lines, Plautus first |
| Read a passage | `nabu show URN` | `nabu_show` | `nabu show urn:cts:greekLit:tlg0012.tlg001.perseus-grc2:1.1` — the line, its licence and date, the work's other holdings |
| Mend a reference | `nabu clarify QUERY` | `nabu_clarify` | `nabu clarify "Aenied 1.1"` — Aeneid 1.1, the misspelling named as a guess |
| One verse in every witness | `nabu align REF` | `nabu_align` | `nabu align "MARK 2.3"` — Greek, Latin, Gothic, Armenian, Slavonic … |
| How each version renders a word | `nabu align --renderings LEMMA --work ID` | `nabu_align` (its `renderings`) | `nabu align --renderings λόγος --work nt` — Gothic *waurd*, Slavonic *слово*, Latin *verbum* and *sermo*, each with its verses |
| Who quotes this passage | `nabu parallels URN` | `nabu_parallels` | `nabu parallels urn:cts:greekLit:tlg0012.tlg001.perseus-grc2:1.1` — the texts that quote μῆνιν ἄειδε |
| The mined cross-references | `nabu links URN` | `nabu_links` | `nabu links urn:nabu:sblgnt:matt:4.4` — the verse's other editions and the patristic echoes |
| Formulas and a text's vocabulary | `nabu formulas SCOPE` · `nabu vocab URN` | `nabu_vocab` (formulas: command line only) | `nabu formulas aspr --min-count 5` — *saga hwæt ic hatte* among the Old English formulas |
| Cite a passage | `nabu cite URN` · `nabu changelog SOURCE` | `nabu_show` (its `citation`) | `nabu cite urn:cts:greekLit:tlg0012.tlg001.perseus-grc2:1.1` — licence, revision, text hash, library state |
| Save a result and run it again | `nabu search QUERY --save NAME` · `nabu rerun NAME` | command line only | `nabu rerun gallia` — the same search on today's library: the two library states, the totals, what was added or is gone |
| Look a word up | `nabu define LEMMA` · `--senses` for the passages under each sense | `nabu_define` | `nabu define μῆνις` — LSJ first, its citations resolved to held passages |
| Walk a word's etymology | `nabu etym LEMMA` | `nabu_etym` | `nabu etym богъ --lang chu` — \*bogъ, then \*bʰeh₂g- |
| Cognates side by side | `nabu cognates TARGET` | `nabu_cognates` | `nabu cognates "LUKE 14.34" --langs got,chu` — Gothic *salt* beside Slavonic *солъ* |
| A word's history | `nabu lemma FORM` | `nabu_lemma` | `nabu lemma tulit --lang lat` — a form of *fero*, with the card's command |
| A word's company · a period's words · a frequency list | `nabu collocates LEMMA` · `nabu keywords` · `nabu freq` | `nabu_collocates` · `nabu_keywords` · `nabu_freq` | `nabu keywords --lang grc --century -4 --against 2` — *nomos*, *dikaios*, *dikastes* mark fourth-century BCE Greek off from the second century CE |
| Names of people and places | `nabu entity NAME` · `nabu person NAME` | `nabu_entity` · `nabu_person` | `nabu entity Κροῖσος` — every passage naming Croesus, counted exactly |
| Word senses | `nabu sense TERM` · `nabu concord --sense ID` | `nabu_concord` (its `sense`; the sense desk: command line only) | `nabu sense finger` — the finger of the hand apart from the measure |
| Signs and characters | `nabu char CHAR` · `nabu signs TEXT` · `nabu info QUERY` | `nabu_char` · `nabu_signs` | `nabu signs "lugal-e e2 mu-du3"` — sign by sign, 𒈗 𒂊 𒂍 𒈬 𒆕 |
| An ancient place | `nabu place NAME` | `nabu_place` | `nabu place Segesta` — Pleiades 462487 and the holdings found there |
| Languages, desks, kinds | `nabu language CODE` · `nabu axis NAME` · `nabu kind census` | `nabu_language` · `nabu_kind` (desks: command line only) | `nabu language gkm` — Medieval Greek, its family and holdings |
| What the library holds | `nabu list [SOURCE]` · `nabu status` | `nabu_list` · `nabu_status` | `nabu list sblgnt` — the shelf's card: licence, counts, dates |
| Take data out | `nabu export` | command line only | `nabu export documents --source sblgnt --with-axes` — a table with its licence manifest; `export passages --stratum` draws a seeded sample |
| Read in the browser | `nabu server` | the browser pages themselves | `nabu server` — Nabu Server, a local front end with a screen for searching, reading, the dictionary, signs, the concordance, descent, lemmas, witnesses, places, people, languages, holdings, word statistics, cuneiform sign by sign, a text's vocabulary and saved result sets; for local installs only |
| Ask an assistant | `nabu mcp` | every tool above | `nabu mcp` — the read-only server an assistant connects to ([Assistant]({{ '/mcp/' | relative_url }})) |

Growing, syncing, backing up and rebuilding a copy of the library are
on [Running a library]({{ '/running/' | relative_url }}). The sections
below take the commands task by task, with real output from live runs
(trims marked with …).

## Finding text

**Full-text search** (`nabu search QUERY`) runs over the whole corpus
({{ census.passages_display }} passages, {{ census.as_of }}) with
per-language orthographic folding: unaccented μηνιν finds μῆνιν; *iuvenis*,
*juvenis*, and *iuuenis* all resolve; Old English æ/þ/ð and cuneiform
determinatives are handled analogously. Results can be filtered by
language, [license class]({{ '/glossary/' | relative_url }}#licence-class), and — where documents are dated and placed — by
historical year and provenance. The command line shows hits of every
license class, private-research and restricted shelves included, since it
reads the library on your own machine; the assistant tools withhold those
two classes unless a call asks for them explicitly, and Nabu Server never
shows them.

```
$ bin/nabu search 'στρατηγ*' --from 101 --to 300 --place oxyrhynch%
```

finds the strategoi of the Oxyrhynchite nome in the papyri of the second
and third centuries. The chronological axis covers
{{ site.data.dates.dated_documents_display }} dated documents as of
{{ site.data.dates.as_of }} — the Korean historical records, the CDLI and
ORACC tablets, the inscription databases and the papyri foremost among
them; the
century-by-century census is on [Layers]({{ '/layers/' | relative_url }}).
A `--date-basis` flag (October 2026) filters by the date's *provenance
class* — artifact, attributed (a reference list's date of the
manuscript), composition, the author's lifetime, edition, or the visibly-flagged
machine-estimated silver tier — the holdout discipline for dating
research as a search flag.
On the epigraphic shelves, genre facets compose with the same filters:

```
$ bin/nabu search manibus --type epitaph --province Britannia
```

draws on the facet rows recording inscription genre, province,
material, and object type, with uncertain upstream attributions preserved
as such. Across every shelf, the **document-kind axis** (`search --kind
CLASS`) cuts by what a document *is* — funerary, legal, literary/narrative/epic —
over the ruled cross-corpus classes that upstream genre vocabularies fold
onto ({{ site.data.census.kind_documents_display }} documents classified
as of {{ site.data.census.as_of }}; `nabu kind census` prints the class
board, `--unmapped` the raw upstream values still to be mapped, by count
per source, and `--uncovered` the open-vocabulary values no rule covers,
`--limit N` rows of them).

**Chinese, Japanese and Korean text** searches first-class (September
2026): the classical Sinitic shelves — the Chinese canons, the Korean
state records, the Japanese library — write without word boundaries, so
the library maintains a dedicated character-pair index over those
shelves (twenty sources as of October 2026). A query in Han characters or kana
(`nabu search 六龍`) matches exact character sequences at full speed,
composing with every filter below; no segmentation is guessed, ever.

**Stage-aware search** (`search --lect LECT-ID`, August 2026, with the
optional [nabu-lects](https://arvicco.github.io/nabu-lects) registry
synced) filters hits by *historical stage*, the [lect]({{ '/glossary/' | relative_url }}#lect), rather than bare code:
`--lect lat:med` keeps only collections resolving to Medieval Latin,
`--lect lat` matches every Latin stage — prefix semantics over the
registry's `anchor[:stage][/variety][~script][@ortho]` grammar, with stored
codes never touched. See the [Languages]({{ '/languages/' | relative_url }})
page for the lect layer.

**Place-identity search** (`search --place NAME|ns:id`, August 2026): the
provenance filter understands place *identities*, not just spellings. A
namespaced ref (`--place cigs:GIR`, `--place pleiades:912855`) matches
every document whose place claim cites that identity in any spelling —
upstream URL or namespaced mint alike — and a plain name resolves through
the held gazetteers and the [nabu-places](https://arvicco.github.io/nabu-places)
registry's decisions, crosswalk equivalences included, while still
matching verbatim name fields. The page names the lane that answered:

```
$ bin/nabu search lugal --place Girsu --scan --limit 5
…
note: place: "Girsu" → cigs:GIR = pleiades:912855 = cdli-provenience:88 = geonames:93976 (identity refs + name match)
```

`--scan` there is the **filter-first mode** (August 2026): where plain
search asks "where does this term rank corpus-wide?" — and answers with a
corpus-wide sample when the term is too common to rank — `--scan` asks
"which of *these* documents carry the term?", walking the matches in
corpus order intersected with the active filters: deterministic, never
sampled, built for a common word under a selective filter.

**Script search** (`search --script TAG`, August 2026) cuts by writing
system: the held text's script axis or the artifact's original system
where the two differ. `--script ogam` walks the Ogham stones, `--script
grek` finds Greek-alphabet Gaulish:

```
$ bin/nabu search --script grek --limit 3
urn:nabu:riig:ahp-01-01:HRD-a:1 [xtg-Grek]
  καρε[…]μ
```

**Sign search** (`search --sign GLYPH|NAME`, August 2026) is the inverse
of the [sign desk](#the-reference-desk): one cuneiform sign
expands into an OR over its OSL reading values, each hit marking the
value that matched:

```
$ bin/nabu search --sign 𒊬 --lang sux --limit 3
sign: 𒊬  SAR — 26 reading values: e₁₄ kiri₆ ma₄ mu₂ mud₆ … and 14 more
urn:nabu:etcsl:0.2.06:31 [sux]
  cubur-e cu ⟪mu2⟫
```

**Geo-radius search** (`search --within LAT,LON,KM`, August 2026) keeps
documents whose recorded find-location falls inside a radius —
`--within 59.86,17.64,30` walks the runestones raised within 30 km of
Uppsala. All of these compose with each other and with the date, genre,
license, and lect filters.

**Proximity search** (`search A --near B --window N`) keeps only passages
where the second term occurs within *N* words of the first — collocation
probing in the tradition of the TLG interface, and composable with lemma
search:

```
$ bin/nabu search λόγος --near θεός --window 5 --lang grc --limit 3
urn:nabu:glaux:2042-005:1090084 [grc]
  οὐ γὰρ ἐν τῇ ἐπινοίᾳ τῇ ⟪λόγος⟫ ἐστὶν ἡ ⟪θεός⟫, οὐ -δὲ ἐν τῇ θεὸς ἡ λόγος.
urn:nabu:glaux:2042-005:1090947 [grc]
  …τηρήκαμεν ἐξετάζοντες τί διαφέρει τὸ" ὁ ⟪θεός⟫" τοῦ" θεός" καὶ" ὁ ⟪λόγος⟫" τοῦ" λόγος".
urn:cts:greekLit:tlg2934.tlg007.cllg-grc1:73 [grc]
  Εἰ ὁ ⟪θεὸς⟫ ⟪λόγος⟫ καὶ ὁ πατὴρ κατά τί εἰσι δύο, ἡ δὲ σὰρξ…
3 hits (both terms marked; snippet shows the text as stored)
```

(live run of 24 December 2026) — Origen's commentary on John weighing
ὁ θεός against θεός, then John of Damascus *Against the Jacobites*.

**Counting** (`search QUERY --count`) prints the exact number of
matching passages under every active filter, never a sample, so a
frequency claim rests on a count rather than on a page of hits:

```
$ bin/nabu search manibus --lang lat --count
245226 passages match (every match counted under the filters)
```

**Copies folded** (`search QUERY --by-work`) gives one hit per passage
held: where a work's other editions, translations and excerpts carry
the same line, they fold under the first, which names them —
`search "μῆνιν ἄειδε θεὰ" --by-work` returns the *Iliad* once, with
the second edition named beneath it, and then the later texts that
quote it.

**Beyond the text itself.** Three flags search what editions hold
*beside* the text. `--translations` searches the translations held
with an original (the Coptic, cuneiform, Hittite, Old Irish, Samoyedic
and other glossed corpora) and answers with the original passage;
`--annotations` searches the declared annotation layers — regularized
spellings, editors' notes, glossaries, the normalized line beside an
Estonian runosong; `--gloss-lines` searches the word-by-word glosses
some corpora carry (English in the Hebrew Bible and Achaemenid
Babylonian, German in Egyptian and Hittite):

```
$ bin/nabu search Tonyukuk --source tr-wikisource --translations --limit 1
urn:nabu:tr-wikisource:tonyukuk:2-D8 [otk]  — Tonyukuk yazıtı (the Tonyukuk inscription)
  translation: …Bilge Kağan ilinde yazdırdım. Ben Bilge ⟪Tonyukuk⟫.
  original: [...]: 𐱅𐰇𐰼𐰝: 𐰋𐰃𐰠𐰏𐰀: 𐰴𐰍𐰣: 𐰃𐰠𐰭𐰀: 𐰋𐰃𐱅𐰃𐱅𐰓𐰢: 𐰋𐰤: 𐰋𐰃𐰠𐰏𐰀: 𐱃𐰆𐰣𐰪𐰸𐰸:
1 hit in annotation-held translations (the urn is the original passage — nabu show <urn>)
```

**Verse, loans and reading level.** On the scanned Latin and Greek
verse, `--meter H` keeps hexameter lines (`--meter-pattern` an exact
scansion); on Coptic, `--loans grc` keeps passages carrying a word the
corpus marks as borrowed from Greek; and for graded reading,
`--charset CHARS` keeps only passages whose Han characters all fall
inside a set you give — the characters a student has learned so far:

```
$ bin/nabu search arma --meter H --lang lat --limit 1
urn:cts:latinLit:phi0550.phi001.perseus-lat1:5.1076 [lat]
  et fremitum patulis sub naribus edit ad ⟪arma⟫,
$ bin/nabu search --charset 天地玄黃宇宙洪荒日月盈昃辰宿列張 --lang lzh --min-chars 3 --limit 1
urn:nabu:cbeta:X70n1397:0599b07  [lzh]  3 chars
  地玄黃。
```

**Fragment search** (`search --fuzzy FRAGMENT`) matches a damaged-text
fragment anywhere inside a passage, mid-word included, typed straight off
the edition with its editorial brackets:

```
$ bin/nabu search --fuzzy ']ανδρα μοι εν['
urn:nabu:ddbdp:bgu:6:1470:ctr:6 [grc]
  μαρτυροι. ⟪ανδρα μοι εν⟫νεπε μουσα πολυτρο
urn:nabu:elephantine:016317:concave.6 [grc]
  μαρτυροι. ⟪ανδρα μοι εν⟫νεπε μουσα πολυτρο-
2 hits (fuzzy substring; highlights are diacritic-folded)
fuzzy index covers: edb, edcs, edh, edr, elephantine, latinnow, open-etruscan, oracc, papyri-ddbdp
```

— BGU 6.1470, a Hellenistic writing exercise breaking off mid-word through
the opening line of the *Odyssey*, found twice: in the papyri and again in
the Elephantine archive's record of the same sherd (live run of 24
December 2026). The character-trigram index behind this is scoped to the
documentary shelves, where fragment search earns its cost — the papyri,
the cuneiform tablets and the inscription databases, the last line of
every answer naming them.

**Concordance** (`nabu concord QUERY`) prints classic keyword-in-context
lines, column-aligned in the pristine (accented) text and in corpus order —
for scanning usage rather than ranking relevance:

```
$ bin/nabu concord --lemma virtus --width 30 --limit 3
…cipere gloriam et honorem et virtutem quia tu creasti omnia et pro…  urn:cts:greekLit:tlg0031.tlg027.perseus-lat1.tb:113 [lat]
…nus qui occisus est accipere virtutem et divinitatem et sapientiam…  urn:cts:greekLit:tlg0031.tlg027.perseus-lat1.tb:129 [lat]
… gratiarum actio et honor et virtus et fortitudo Deo nostro in s…  urn:cts:greekLit:tlg0031.tlg027.perseus-lat1.tb:183 [lat]
note: the lines come from the first 2,000 matches in corpus order
3 lines of 6,835 matching passages (KWIC; keyword in pristine text; corpus order)
```

The last line gives the total of matching passages — exact, or stated as
"at least" where only a bounded count is possible. `--sort` orders the
lines by the first or second word before or after the keyword (`left1`,
`right2` …), by date or by source; `--sample N --seed S` draws N lines at
random, the same seed giving the same lines; and `--out FILE` writes every
line read to CSV or JSONL with a manifest of the query and filters beside
it:

```
$ bin/nabu concord virtutem --source perseus-latin --sort left1 --sample 3 --seed 7 --width 25
… gradum obtinuit. cuius uirtutem iniuriae non fregerunt,…  urn:cts:latinLit:phi1038.phi001.perseus-lat1:7.5.3 [lat]
…electione uterentur, hi virtutem ipsam sustulerunt.        urn:cts:latinLit:phi0474.phi048.perseus-lat2:3.12 [lat]
…nt, omnia, quae praeter virtutem ipsam viderant, abiecer…  urn:cts:latinLit:phi0474.phi048.perseus-lat1:4.42 [lat]
3 lines sampled (seed 7) of 703 matching passages (KWIC; keyword in pristine text; sorted by left1 (before the keyword))
```

The same concordance is a screen of Nabu Server (`nabu server`, the
Concordance tab): the keyword in one column down the page, right-to-left
lines aligned on the same column, the matches counted by language,
century and source above the lines, the lines ordered by the word before
or after, a page at a time, each line opening the passage in the reader,
and the lines shown saved as a tab-separated file.

**The attic** (`search --withdrawn TERM`, September 2026) searches what
the library no longer serves: passages upstream revised away and
documents upstream withdrew, each hit labelled with *why* it was
withdrawn (an upstream deletion, a revision that pruned it). The
catalog never hard-deletes — text that once entered the library remains
findable, honestly marked, in its own view.

## Words and meanings

Above the letter-for-letter layer sit two ways of searching by what a
word *is* rather than how it is spelled.

**Lemma search** (`search --lemma FORM`) queries by dictionary form
rather than surface string — inflection and suppletion included, so one
query finds a Latin noun in all its cases or a Greek verb across its
stems:

```
$ bin/nabu search --lemma λέγω --limit 3
urn:nabu:glaux:0003-001:21371 [grc]  λέγω → εἰπεῖν  (lay)
  κίνησις γὰρ αὕτη μεγίστη δὴ τοῖς Ἕλλησιν ἐγένετο καὶ μέρει τινὶ τῶν βαρβάρων, ὡς δὲ εἰπεῖν καὶ ἐπὶ π…
urn:nabu:glaux:0003-001:21385 [grc]  λέγω → εἴρηκε  (lay)
  οὐ μὴν οὐ -δὲ βαρβάρους εἴρηκε διὰ τὸ μη -δὲ Ἕλληνάς πω, ὡς ἐμοὶ δοκεῖ, ἀντίπαλον ἐς ἓν ὄνομα ἀποκεκ…
urn:nabu:glaux:0003-001:21415 [grc]  λέγω → λέγουσι  (lay)
  λέγουσι δὲ καὶ οἱ τὰ σαφέστατα Πελοποννησίων μνήμῃ παρὰ τῶν πρότερον δεδεγμένοι Πέλοπά τε πρῶτον πλή…
3 hits (exact lemma match; text is pristine)
```

— Thucydides' first book, the suppletive εἰπεῖν and εἴρηκε answering to
λέγω (live run of 24 December 2026). The same query works wherever a
lemma layer exists: since December 2026 that includes early-modern
French (`search --lemma aimer --source freem` finds Corneille's *aime*
and *aimé*), Classical Tibetan, the eight imperial waka anthologies
(`search --lemma 花 --source hachidaishu`), Middle High German and
Classical Syriac.

The coverage comes in two honestly separated tiers:
**{{ census.gold_lemmas_m }} million [gold]({{ '/glossary/' | relative_url }}#gold-and-silver) annotations** in
{{ census.gold_languages }} languages — human-verified, from the
treebanks — and **{{ census.silver_lemmas_m }} million silver
annotations** in {{ census.silver_languages }} languages, proposed by
machines and *labelled* `[silver]` wherever they surface; `--gold-only`
restricts any lemma query to the human-verified tier, and a machine
guess is never blended into a gold count. The silver tier is grown by
the library's own local lemmatization campaigns — the how and the
honesty rules are written up in
[lemma enrichment](https://github.com/arvicco/nabu/blob/main/docs/lemma-enrichment.md).
A morphology filter (`--morph case=gen,number=pl`, in Universal
Dependencies vocabulary) restricts hits to attestations with the stated
gold morphology; given alone with a language or a source
(`search --morph case=dat,number=pl --lang got`) it lists every passage
holding a word of that morphology, whatever its lemma, walking that
language's annotated passages in order (a walk that stops early says so).
Where a corpus glosses its words, `--gloss WORD`
keeps the attestations whose gloss carries the word — the Hebrew מלך
where the gloss says *king*:

```
$ bin/nabu search --lemma מֶלֶךְ --gloss king --source bhsa --limit 1
urn:nabu:bhsa:1chr:1.43 [hbo]  מלך → מְּלָכִ֗ים, מָלְכוּ֙, מְלָךְ, מֶ֖לֶךְ  (…)  ‘king; be king’
  וְאֵלֶּה הַמְּלָכִים אֲשֶׁר מָלְכוּ בְּאֶרֶץ אֱדֹום לִפְנֵי מְלָךְ־מֶלֶךְ לִבְנֵי יִשְׂרָאֵ…
1 hit (exact lemma match; text is pristine)
```

The annotated texts can also be asked word by word, in the bracket
notation of CQP and Sketch Engine: `search --tokens` takes one bracket per
word, the words adjacent in one sentence, each bracket naming the word,
its lemma, its part of speech (Universal Dependencies' NOUN, VERB, ADP …;
the PROIEL and AGDT tags are read in the same names) or its morphology.
`search --tokens '[pos="ADP"] [case="dat" & number="pl"]' --lang got`
gives every preposition followed by a dative plural in the Gothic Bible —
*faura liugnapraufetum*, *bi akranam*, *af þaurnum* — one line per match,
the matched words marked and each word's lemma, part of speech and
morphology beneath. `--count` totals the matches. The keys each treebank
family stores, and so what each condition can find, are tabled in
[the token query](https://github.com/arvicco/nabu/blob/main/docs/token-query.md).

**Attestation profiles** (`nabu lemma FORM --language CODE`, October
2026) answer the diachronic question from precompiled rollups,
instantly: first and last attested century — each with the date's
provenance class — a per-century frequency curve with the gold and
silver tiers shown separately, top sources, and the dictionary
entries for the form. Beside each century's count stands its rate per
million lemmatized words of that language, century and tier, with the
denominator printed next to it, and the same again by language stage
(Koine, Classical Latin…) — so a century the library holds much of
never reads as a century that used the word more; the card states what
it counts as a word and how much of the language is dated
(December 2026; the assistant reads it as `nabu_lemma`). `--earliest N`
lists the N earliest attesting passages instead, each with its date and
the kind of date it is. The same rollups serve `nabu language CODE --curve`
(a language's attestation curve across the centuries) and
`nabu language --mixing` (the multilingual-documents census) — the
demography questions as desk commands.

**From a form to its lemma.** Given a word that is not a dictionary form
but an inflected one, `nabu lemma` says which lemmas it is a form of,
with the passages spelling it that way and the command for the lemma's
card; an ambiguous form lists every candidate:

```
$ bin/nabu lemma tulit --lang lat
lemma tulit [lat]: not a lemma — tulit is a form of:
  fero   695 passages spelled tulit · the lemma: 7,860 attestations [lat] (3,753 gold · 4,107 silver) · from digiliblt, lasla, ud
  …
  the lemma's card: nabu lemma fero --lang lat
```

**Names across their forms** (`nabu entity NAME`) counts every passage
that names a person or place, exactly: the names an edition marks, every
passage whose lemma layer carries the name in any case, and the other
texts by the name's attested forms, a passage found twice counted once.
The answer states what it cannot cover — a text with no lemma layer that
uses an unlisted form, the name in another language (`--also croesus`
adds it), a mention without the name:

```
$ bin/nabu entity Κροῖσος --limit 3
entity "Κροῖσος": 2,523 passages name it (exact count, 618 documents)
  marked by an edition  2 passages
  by lemma              1,214 passages in 6 lemmatized sources, any form
  by listed form        2,523 passages, whole words, case and accents folded
  …
```

**Word senses** (`nabu sense TERM`) finds passages by the sense their
words are annotated with, where a corpus records senses — the Digital
Corpus of Sanskrit's tokens cite WordNet-shaped sense ids, so `nabu sense
finger` keeps the finger of the hand apart from the finger as a measure
of length (two senses, 320 passages between them, 24 December 2026).
`nabu concord --sense 59344` gives the concordance of one sense: the
keyword is the very token that cites it, so `--sense 59344 --lemma aṅguli`
shows *aṅguli* only where it means the measure, and the footer names the
other words the sense is cited through (*aṅgula*, *aṅgulaka*…). A sense
name that names several senses is answered with their ids.

**Semantic search** (`search --similar URN`, September 2026) finds
passages by *meaning*: anchor on any passage of the literary core and
get its nearest same-language neighbors — the same line in another held
edition, a quotation drifted by memory, a paraphrase — ranked and
banded *close / near / loose*, with the model named so a statistical
match is never mistaken for a curated alignment. Behind it is a local
vector store you build once with `nabu embed` (fully on your machine; no
text leaves it) and top up incrementally after every sync.
The plain-language write-up — what embedding is, what it can and cannot
answer — is
[embed.md](https://github.com/arvicco/nabu/blob/main/docs/embed.md).

## Reading and citing

**Retrieval by citation** (`nabu show URN`) returns a passage, a whole
document, or a citation range, with license, revision, and the full
provenance trail. `--context N` lists the N lines before and after a
passage, the passage marked, and the card names the document's own page
upstream where the library holds one. `--random` pulls something off a shelf; `--parallel`
pairs the aligned English translation, span-grouped and honest when the
translation's citation grain is coarser than the original:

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

**Mending a reference** (`nabu clarify QUERY`) reads a half-remembered
reference honestly: a urn or its prefix, a title or its misspelling, or a
title with a citation ("Aenied 1.1" is taken for Aeneid 1.1, the guess
named as one). Its first lines say what the input was taken for and the
command that answers it, then every other reading with its own command;
an ambiguous reference — a citation several editions hold — resolves to
none of them and lists each. `--limit N` sets how many candidates are
listed (ten by default). The box at the top of Nabu Server makes the same
decision.

**Alignment** (`nabu align REF`) renders one citation across every witness
of a registered work — the parallel New Testament (the Greek editions and
the Greek manuscripts transcribed one by one, Latin, Gothic, Armenian,
Old Church Slavonic, Old English, Coptic, Syriac, the medieval Castilian
Bibles and English) and the Septuagint ↔ Vulgate ↔ English Old Testament
ship as flagships; the first line says how many of the registered
witnesses attest the reference, and a full example opens the
[Home]({{ '/' | relative_url }}) page.

**Collation** (`align REF --collate`) turns the aligned witnesses into a
compact apparatus: a base reading with per-witness divergences, computed
per language-and-script group. Words are compared the way the search
matches them — case, accents, breathings and final sigma folded — so an
unaccented majuscule transcription shows only its real variants (a
transposed word, a numeral for a number word, a rewritten clause), each
quoted as the witness writes it; `--orthography` adds the spelling-only
differences. Witnesses in a different script family are
rendered undiffed and labelled as such — the tool does not pretend that a
Cyrillic and a Latin-transliteration witness can be mechanically collated.

```
$ bin/nabu align "MARK 2.3" --collate --base zographensis
```

**Renderings** (`nabu align --renderings LEMMA --work ID`) answers a
translator's question over a whole aligned work: how does each version
render one word of the base? In the verses where the base witness has the
lemma, it lists the lemmas each other witness writes, from the gold
lemmas the treebanks store, each with the number of verses it shares and
a Dice score over verses (1.00 = exactly the same verses). The alignment
is by verse, not word by word, so the first rows are the renderings and
the rest are their company; a witness that stores no lemmas says so.
`--witness` narrows the versions read, `--base` reads the lemma in
another witness, and `nabu export align --renderings LEMMA` prints the
same answer beside the verse pairs it writes.

```
$ bin/nabu align --renderings λόγος --work nt --witness gothic-nt,marianus
gothic-nt — Gothic [got]   license: nc   137 of the 300 verses attested
    lemma    verses   Dice
    waurd       127   0.84
    …
marianus — Old Church Slavonic [chu]   license: nc   118 of the 300 verses attested
    lemma    verses   Dice
    слово       117   0.98
```

**Citation** (`nabu cite URN`) prints a passage or a whole document as a
citation — author and title, the source's own licence wording and credit
line, the upstream revision, a hash of the text, and the *library state*
it came from, so a reader can tell whether their library holds the same
text — in plain text, BibTeX (`--format bibtex`) or CSL-JSON:

```
$ bin/nabu cite urn:cts:greekLit:tlg0012.tlg001.perseus-grc2:1.1
Homer. Iliad. urn:cts:greekLit:tlg0012.tlg001.perseus-grc2:1.1 (passage, revision 1).
Perseus Digital Library — canonical Greek literature (perseus-greek), https://github.com/PerseusDL/canonical-greekLit — upstream pin daa9bbe6fd77, last synced 2026-12-12 (retrieval date not recorded).
Licence: CC BY-SA 4.0 [attribution]
…
```

The whole citation, and what each licence class lets a reader do, are on
[Cite and reuse]({{ '/cite/' | relative_url }}).

`nabu changelog SOURCE` lists what each sync of a source added, revised
and withdrew, newest first, so a change between two citations can be
dated.

**Saved result sets.** Add `--save NAME` to `search`, `concord` or
`lemma` and the result is kept under the name: the query, every filter,
the library state, the total and the hit addresses, in the reader's own
`local/` folder, where a rebuild never touches it. `nabu rerun NAME` runs
the same command on today's library and says what changed: the two
library states, the total before and after, the addresses added and gone,
or "unchanged". `nabu rerun --list` lists the saved sets, and `nabu rerun
NAME --cite` prints the set's citation line:

```
$ bin/nabu search "Gallia est omnis divisa" --source perseus-latin --limit 5 --save gallia
…
saved "gallia": 2 hits · library state f965a222ce1c01f3 (not yet recorded)
$ bin/nabu rerun gallia
rerun "gallia": nabu search "Gallia est omnis divisa" --source perseus-latin --limit 5
  saved 2026-12-27 on Nabu 1.9.0; today on Nabu 1.9.0
  library state f965a222ce1c01f3 (not yet recorded), the same today
  total: 2 → 2
unchanged: the same addresses in the same order, and the same total
cite: Nabu result set "gallia": nabu search "Gallia est omnis divisa" --source perseus-latin --limit 5 — 2 hits, library state f965a222ce1c01f3, Nabu 1.9.0, saved 2026-12-27.
```

**Export** (`nabu export --format plain|jsonl`) streams the corpus out
with language and license filters — the exit format, so the collection is
never captive to its own tooling. Since October 2026 the same door
serves **research tables**: `export documents --with-axes` (every
document with its language, stage, script, date envelope, place, genre
and kind), `export links` (the mined cross-reference graph) and
`export lemmas` (the attestation matrix) write CSV or JSONL with a
**license manifest** beside every file — the generation time, the
filters, every column documented, and every source drawn on with its
license class; `--license-class open,attribution` cuts a provably
redistributable set.

## The reference desk

**Dictionary lookup** (`nabu define LEMMA`) queries the reference shelf
({{ census.dictionary_shelves }} dictionary shelves,
{{ census.dictionary_entries_display }} entries as of
{{ census.as_of }}: LSJ, Lewis &amp; Short, Bosworth-Toller,
Monier-Williams, the reconstruction dictionaries, the StarLing bases
with Vasmer, the Slovenian historical dictionaries, the Hebrew and
Egyptian lexica, the Sino-Japanese desk, and on), with the
entry's citations resolved to live passages in the local catalog:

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

When more than one dictionary holds the word, an overview line per
dictionary leads, and the standard dictionary of the language comes
first. After the entries, `define` follows the word into the
dictionaries of its earlier and later stages, joined only by the
etymologies and descendant lists the dictionaries themselves state:
`define cyning --lang ang` ends with Middle English *king* in Mayhew and
Skeat, the Middle English Dictionary and Wiktionary, then the early
modern English word-books. Two other doors lead in: `--meaning WORD
--lang CODE` looks up by meaning (`define --meaning anger --lang grc`
lists the Greek headwords defined as *anger* — χόλος, σκυσμός and over a
hundred more, those defined as the word first, then those among whose
senses it stands, then mentions), and `--root` looks an Arabic root up in
Lane's *Lexicon* in Arabic script, Buckwalter or DMG transliteration.

**Attestations per sense** (`define WORD --senses`, or `--attest`) prints,
in place of each entry's body, its senses, and under each the held
passages its own citations reach: how many citations the sense carries
and how many resolve, the earliest dated passage, then the passages oldest
first with the first three quoted (`--long`: all), and at the end the
coverage and the unresolved by reason. LSJ and Lewis & Short attach their
citations to senses: `define μῆνις --lang grc --senses` lists LSJ's sense
"wrath" with 18 of its 22 citations in held passages, from Iliad 5.34 and
1.1 down to Themistius (29 December 2026).

**Etymology** (`nabu etym LEMMA`) walks an attested lemma to the
reconstructions that name it among their descendants, then up the
proto-to-proto chain — through the intermediate shelves where they exist
(Latin through Proto-Italic to Proto-Indo-European, for instance) — each
stage listing cognates with corpus attestation counts, and curated loan
events labelled as such. Plain-ASCII input is accepted for reconstructed
forms:

```
$ bin/nabu etym богъ --lang chu
богъ [chu] → *bogъ [sla-pro] — gloss: god
← *bʰeh₂g- [ine-pro] — gloss: to divide, distribute, allot
  reflexes: [grc] ἔφᾰγον, [sa] भक्ष (bhakṣá), …
```

Since 14 July 2026 three expert-curated witnesses answer beside the
Wiktionary-derived chains: the IE-CoR cognacy database (4,981 cognate
sets), the LIV verbal roots, and de Vaan's Latin etymological dictionary —
so the same walk can be checked against independently curated scholarship.
The StarLing bases joined on 17 July 2026 (Pokorny, Nikolayev's PIE
database, Vasmer, Common Germanic, Baltic) and have since grown to dozens
of databases, Altaic and North Caucasian to Yenisseian, and where the crosswalk has
no reconstruction path for a form, `etym` now falls back to the plain
dictionary lookup rather than missing what `define` would find.

**Language cards** (`nabu language CODE`) explain any language code the
library surfaces — the corpus languages and the {{ census.etym_codes }}
etymology codes that appear in `etym` cognate lists — on one card: name, family,
curated historical context, and the code's live holdings in the catalog.
Where the code is a registered anchor in the
[nabu-lects](https://arvicco.github.io/nabu-lects) registry, the card
ends with the **stage ladder** — live holdings per historical stage
(Classical, Late, Medieval Latin…), reconstructed stages asterisked.
An unknown code is reported honestly, with a family hint;
`nabu language --list` prints the held languages. The assistant reads
the same card, and the same list, as `nabu_language`.

```
$ bin/nabu language gkm
```

**One front door** (`nabu info QUERY`) answers "what is this?" across
the three desk namespaces — a single character or sign code goes to the
sign card, a language code or lect id to the language card, a script tag
or name (`nabu info glag`) to the curated script card — dispatching to
the existing cards unchanged and missing honestly when nothing matches.

**Person cards** (`nabu person NAME|REF`) look a historical person up in
the derived person index — the China Biographical Database slice, some
660,000 persons of Chinese history (September 2026). A name in hanzi or
pinyin, a courtesy or studio name, or an authority ref keys the same
card; matching is exact under the shared fold, never fuzzy, and homonyms
print every card:

```
$ bin/nabu person 王安石
王安石 · Wang Anshi  cbdb:1762
  1021–1086 · 宋 Song
```

**Sign cards** (`nabu char CHAR`) put one glyph on the desk, dispatched
by script. A Han character gets the dictionary-shelf card (structure,
readings, and a diachronic column from Old Chinese through the Heian
dictionaries) — and the door works in reverse: a pinyin reading
(`nabu char wen`, tones optional) or a Japanese on/kun reading — kana
(`nabu char ひと`) or plain romaji on the dictionary-caps convention,
CAPS for on'yomi (`nabu char TAI`), lowercase for kun'yomi
(`nabu char kuni`) — lists every character that carries it. A **cuneiform** sign — glyph, sign name, spelled value, or sign-list
number (`nabu char 𒊬`, `nabu char SAR`, `nabu char szesz`,
`nabu char MZL535`, bare `nabu char 852` matched across every held
list) — gets the Oracc Sign List card: sign name, the MZL/LAK/ABZL/HZL/ŠL print-list
concordances, every reading by language, the CDLI meaning glosses,
Wiktionary's sense glosses (𒊬: "orchard", "to write (on), inscribe" —
the kaikki Sumerian shelf), variant forms, and how often each spelled
value actually occurs across the held tablet corpora. An **Egyptian
hieroglyph** (`nabu char 𓅃`, or
by Gardiner-style code `nabu char G5`) gets the Unicode 18 Unikemet
card: catalog code, description, function, phonetic value, the
JSesh/Hieroglyphica/IFAO concordances, and the sign's attestation across
the held AES corpus's sign annotations. An ambiguous value lists every
candidate sign, never one silently; `--json` on the sign cards emits a
frozen machine contract. The token-by-token sibling is `nabu signs`,
which reads whole transliterated lines through the same sign list.

```
$ bin/nabu char 𒊬
𒊬  SAR  ·  U+122AC
sign lists: LAK 215 · ABZL 385 · HZL 353 · MZL 541 · …
values (OSL): kiri₆ · mu₂ · nisi · sar · šar · …
meanings (CDLI): sar → v. to write; n. vegetable · kiri₆ → n. garden
in the corpus: sar 100333 · nisi 27997 · kiri₆ 8737 · …
```

**A letter's descent across scripts** (`nabu char LETTER --descent`, the
sign tool's `descent`) climbs from one letter to the earliest letter the
held character entries of English Wiktionary name — the Translingual
entries and the letter entries of every held language section — and lists the
letters derived from it, as a tree with each letter's script. Every step
names the entry it was read from — the entry's Descendants list, or the
wording of its etymology ("From the Etruscan letter 𐌀 (a), from the
Ancient Greek letter Α …, derived from the Phoenician letter 𐤀"), read
by a small grammar that takes only the house phrasings and marks a
hedged step ("Possibly from …"). A step is what the cited entry says,
not a ruling; where several entries state it, all are cited. `--json`
gives the record the Descent screen of `nabu server` draws.

```
$ bin/nabu char 𐤀 --descent
up — to the earliest letter the entries name:
  𐤀 ← from 𓃾 [Egyptian Hieroglyphs] — A entry, etymology
down — 48 letters (Greek 1 · Old Italic 1 · Latin 2 · Runic 5 · …):
  Α (A) [Greek] ← derived from 𐤀 — A entry, etymology
    𐌀 (a) [Old Italic] ← from Α — A entry, etymology
      A [Latin] ← descendant 𐌀 — 𐌀 entry, descendants list
```

**Place cards** (`nabu place NAME|ID`) are the library's third dimension,
after language and time: one ancient place resolved through the local
Pleiades gazetteer dump — title, id, place types, attested period span,
representative point — followed by each source's holdings at that place,
counted over the Pleiades ids the epigraphic sources themselves assert in
their headers (never fuzzy-matched). Input is a Pleiades numeric id or an
exact title; id-less documents whose findspot text mentions the name are
listed as a separate, honestly labelled tail. When a shown inscription
carries such an id and the dump is on disk, `nabu show` adds a one-line
findspot resolution too. Since the places program (August 2026) the
holdings side reads a **multi-gazetteer index** (Pleiades, Trismegistos
Geo, CIGS — joined since by the China Historical GIS, the historical
placenames of Japan, and the al-Ṯurayyā gazetteer of the early Islamic
world) and `nabu place apply` projects the
[nabu-places](https://arvicco.github.io/nabu-places/) registry's matching
decisions into the catalog — see [Places]({{ '/layers/' | relative_url }}#places)
for the system and the coverage census.

```
$ bin/nabu place Segesta
$ bin/nabu place apply
```

**Cognates in parallel** (`nabu cognates TARGET`) crosses the etymological
crosswalk with the alignment hub: verses of an aligned work where witnesses
in two or more languages use reflexes of the same reconstructed root, found
without any surface-form resemblance:

```
$ bin/nabu cognates "LUKE 14.34" --langs got,chu
LUKE 14.34  *sḗh₂l [ine-pro · attribution]
    chu  соль — attested as солъ
    got  salt
```

The whole Gothic × Old Church Slavonic New Testament yields roughly 300
such verses across 30 roots in under a second; each hit names the
dictionary shelf on which the languages meet, so a Proto-Germanic meet for
a Slavic word is flagged as a likely borrowing rather than common descent.

## The corpus reads itself

**Intertext** (`nabu parallels URN`) is passage-anchored quotation and echo
discovery: point at one passage and find where the corpus quotes or reworks
it, ranked by shared rare phrases, with elision folded across editions (so
Matthew 4:4 finds Septuagint Deuteronomy 8:3). Gold-lemmatized anchors also
surface re-inflected allusions through rare lemmas. Its statistical
sibling is `search --similar` [above](#words-and-meanings) — parallels
ranks shared *phrases* with evidence, semantic search ranks shared
*meaning*; the two answer different questions and neither pretends to be
the other.

```
$ bin/nabu parallels urn:nabu:sblgnt:matt:4.4
parallels of urn:nabu:sblgnt:matt:4.4 — ΚΑΤΑ ΜΑΘΘΑΙΟΝ
  also held in 16: urn:cts:greekLit:tlg0031.tlg001.cllg-grc1:4.4, … and 13 more (--long)
urn:cts:greekLit:tlg0527.tlg005.1st1K-grc1:8.3 [grc]  score 0.20 · 9 grams · composed earlier
  ουκ επ αρτω μονω ζησεται ο ανθρωποσ αλλ επι παντι ρηματι
  εκπορευομενω δια στοματοσ θεου
…
```

(live run of 26 December 2026) — the first hit is Deuteronomy 8:3 in
the Septuagint, the verse Jesus quotes, then Philo and the fathers.

At corpus scale the same engine runs as a **batch producer**
(`parallels SCOPE --batch`): per-language tuning profiles
(`--profile latin` probes word trigrams past a Latin function-word
stop list; `--profile chinese` probes character 4-grams through the
CJK bigram index — the fix that first made Chinese parallels answer
at all), resumable chunking whose cursor survives a killed run, and
full run provenance on every minted edge.

**Formula mining** (`nabu formulas SCOPE`) points the same machinery inward:
the repeated formulas within a corpus slice, ranked by count and length —
Homer's ὣς ἔφαθ᾽ οἵ δ᾽ (72 occurrences), the *Beowulf maþelode bearn
Ecgþeowes* speech formula, the Old English riddle refrain *saga hwæt ic
hatte*.

```
$ bin/nabu formulas aspr --min-count 5
```

**The links graph** (`nabu links URN`) reads back the mined cross-reference
graph: every batch-produced edge touching a URN — parallels, formulas,
cognates — with its evidence and a provenance footer naming the producing
run. Edges live in their own journal database and survive catalog rebuilds.
The mined passage-to-passage parallels cover part of the library only:
Matthew in the SBLGNT, the Perseus Latin shelf, and one run over the
Book of Changes commentaries of the Kanripo classics (KR1a). Elsewhere a
URN shows the edges the other producers wrote (references, formulas,
cognates, translations), or none.

**Vocabulary profiling** (`nabu vocab URN`) computes a lemma-frequency
profile of a document or range against the gold-lemma corpus: distinctive
vocabulary by log-odds (Caesar surfaces *legio* and *proelium*; Cicero's
*De officiis* surfaces *officium*, *honestas*, *decorum*) and the
in-document hapax legomena. A text lemmatized only by an automatic layer
(the Derge Kangyur's Tibetan, the Pali canon) profiles too, counted per
passage and compared with the same language across the library, and says
so on the card. With `--by-century` it plots the shape of the
dated corpus, or one word's fortunes, across historical centuries:

```
$ bin/nabu vocab --by-century 'στρατηγ*' --lang grc
```

peaks in the second century CE.

**Collocates and keywords** (December 2026). `nabu collocates LEMMA
--lang CODE` ranks the lemmas found together with a lemma by logDice
(Rychlý 2008), each with the passages they share and its own passages;
together means the same passage, not a window of words, and the answer
says so; a passage of more than 80 lemmas (a chapter or a page, as some
sources cut their text) is left out, since it holds every frequent word
of the language. A lemma in more than 10,000 passages is read through an evenly
spread sample, and the answer says that too. `--with LEMMA` opens the
passages holding both. `nabu keywords` sets one subcorpus against
another — a language narrowed by century and source, against another
century, language or source — and ranks the lemmas commoner in the first
by log-likelihood among the lemmas at least twice as frequent there by
log ratio, comparing like for like by lemmatizing source and leaving
closed-class words out (`--all-words` keeps them); every rule is printed
under the list:

```
$ bin/nabu keywords --lang grc --century -4 --against 2
$ bin/nabu keywords --lang goh --against-lang gmh
```

Both read only precompiled data (the lemma index and its frequency
table; the lemma rollup). The assistant reads them as
`nabu_collocates` and `nabu_keywords`.

`--window N` counts a collocate only within N words of the lemma, and
`--words` reads the word forms of the text itself, in a window of five
words either side, ranked by logDice, log-likelihood (`--measure ll`) or
mutual information (`--measure mi`), with the sample, the seed and
anything the time budget cut short said under the list. `keywords --of
URN --against-of URN` sets books against books; an edition with no
lemmas is read in a lemmatized edition of the same book, and the answer
names it:

```
$ bin/nabu collocates γλαυκῶπις --lang grc --window 2
$ bin/nabu keywords --of urn:nabu:sblgnt:john --against-of urn:nabu:sblgnt:mark
```

**Frequency lists.** `nabu freq` lists the commonest word forms or
lemmas (`--lemma`) of a language, a source or one document, with counts
and rates per million — exact for a document or a small source, a seeded
sample past that, said so. The assistant reads it as `nabu_freq`.

```
$ bin/nabu freq --lang grc --lemma
$ bin/nabu freq urn:nabu:diorisis:0012:001 --lemma
```

## Ask your model

Everything above is also available *in conversation*: the library ships
a read-only [MCP server]({{ '/mcp/' | relative_url }})
(`bin/nabu mcp`) exposing {{ site.data.mcp.tool_count }} tools — {% for tool in site.data.mcp.tools %}{% if forloop.last %}and {% endif %}`{{ tool.name }}`{% unless forloop.last %}, {% endunless %}{% endfor %}
([what each one does]({{ '/mcp/#the-tools' | relative_url }})) — so an AI assistant wired
to your library can search, cite, align, and etymologize over it
mid-discussion. The [Assistant page]({{ '/mcp/' | relative_url }}) runs a
demo of it in one command; wiring it to your own full library (Claude
Code finds it by itself in the checkout; Claude Desktop and other
clients take one entry) is on the same page under
[Connect your own library]({{ '/mcp/#connect-your-own-library' | relative_url }});
restricted material is excluded by default, license classes ride every
payload, and nothing is ever written. The command-line search modes
travel with it: `nabu_search` takes the `lect` historical-stage filter
and, since September 2026, a `similar_to` anchor — the
[semantic-search lane](#words-and-meanings) in conversation, banded and
model-named like its CLI twin.

The point is composition: a research question is usually two or three
tools, not one. Every example below — and every "Ask your model" block
on the [axis pages]({{ '/axis/' | relative_url }}) — was run live
against this library before it was written down; nothing is invented.

- **“Who quotes the opening of the Iliad?”** — `nabu_parallels` on
  Iliad 1.1 returns Galen, a spurious *Ars Rhetorica*, Sextus
  Empiricus (seven loci) and Dio Chrysostom's Trojan oration sharing
  μῆνιν ἄειδε, each with the matched
  phrase and a urn `nabu_show` opens in pristine text.
- **“Show me MARK 2.3 in every witness.”** — `nabu_align` returns
  every witness that attests the verse at once: the Greek editions and
  manuscripts, Latin, Gothic, Armenian, the Old Church Slavonic codices,
  Old English, Sahidic and Bohairic Coptic, Syriac, the medieval
  Castilian Bibles, English. `collate: true` turns them into an
  apparatus.
- **“Where does Gothic *guþ* come from?”** — `nabu_etym` walks it to
  Proto-Germanic *\*gudą* (64 cognates, nine attested here with counts)
  and the PIE ancestors above it.
- **“What survives from Segesta?”** — `nabu_place` resolves the
  gazetteer card (Pleiades 462487) and counts the library's holdings
  at that place, per source.
- **“Attestations of *šarru* 'king'?”** — `nabu_search` by lemma
  resolves the logogram LUGAL through ORACC's lemmatization; the first
  hits are the Cyrus Cylinder.

Each desk has its own examples — and its own conventions (Hittite is
typed syllabified, Old Japanese romanized) — on its
[axis page]({{ '/axis/' | relative_url }}) under **Ask your model**.

**The same record for a script.** `--json` on `nabu search`, `nabu concord`,
`nabu lemma`, `nabu define` and `nabu etym` prints the record the assistant
tool gives for the same request — one shape for a script and an assistant —
as JSON on stdout, with nothing else there and every script written as
itself (μῆνιν stays μῆνιν, never an escape code). Every licence class is served, as
everywhere on the command line; the page size is the command's own, within
the tool's ceiling; an option the record has no place for is refused with a
message, never dropped.

```
$ bin/nabu search 'μῆνιν ἄειδε' --limit 5 --json
$ bin/nabu define λόγος --lang grc --json
```

## What is held

**The content census** (`nabu list [SOURCE]`) is the what-is-held view
beside `nabu status`'s sync-state view: bare, it prints one line per
shelf with document, passage, and entry counts, languages, and the
effective license-class mix; with a source it prints that shelf's card —
identity, credit line, the curated dossier description, per-language
breakdown, and date-axis and facet coverage — and
`--documents` / `--entries` / `--collections` enumerate the holdings
with filters.

```
$ bin/nabu list
$ bin/nabu list corph --documents --limit 10
```

**Working by research desk.** The flat source list is also tagged into
{{ census.desks }} [research desks]({{ '/axis/' | relative_url }}) (the CLI
calls them axes) — scholarly hats such as the Classicist, the
Assyriologist, the Sinologist. A source wears every desk it serves:
`nabu list --axis NAME` groups the census under a desk, `nabu search
--axis NAME` scopes a query to a desk's shelves (the multi-source
generalization of `--source`), and `nabu axis NAME` prints the desk card —
members, live holdings, and gold coverage. Each desk's own page collects its
shelves, instruments, CLI recipes and terminal setup.

```
$ bin/nabu axis celtic
$ bin/nabu search μηνιν --axis celtic
```

**Two tiers.** Every text source is filed in one of two tiers. The print
tier holds the printed books of 1500–1800 — the early English, American
and eighteenth-century books keyed by hand, the large machine-read
collections of early European print, and the Japanese rare-books
collection; the core is everything else, from the oldest tablets to
nineteenth- and twentieth-century literature. A source is print when
nine-tenths of its dated text is from 1500 on and it is held as the
printed book itself; letters and records, editions of older works, and
the oldest written record of a language stay in the core. `nabu list`
marks each print source and states the tier's size, `nabu status SOURCE`
names the source's tier, and both take `--tier core` or `--tier print`.
Every search reads the core unless asked otherwise — plain text search,
counts, scans, proximity, lemma, fragment, translation, annotation and
gloss search, semantic neighbours, the concordance and the word plotted
by century alike: `--tier print` reads the printed books alone,
`--tier all` the whole library, and `--source` reads that source's own
tier. A count in the core and a count in print add up to the count over
the whole library. Every page says which tier it searched, and when the
page comes back short it checks the other tier once and says if that
tier has matches too. The assistant's search and concordance tools take
the same choice as `tier`.

```
$ bin/nabu list --tier print
$ bin/nabu search "arma virumque cano"
$ bin/nabu search "Of Mans First Disobedience" --tier print
$ bin/nabu search love --count --tier all
$ bin/nabu concord quidditas --tier print
```

**Text quality.** Every source states how its text came to be: `edited`
(an edition, a curated database or an annotated corpus), `transcribed`
(keyed by hand from the print or the manuscript), `corrected-ocr`,
`machine-read` (read from the scans by a language model), `raw-ocr` (OCR
or handwriting recognition as the engine read it) or
`machine-translated`. A search hit or concordance line from a source
whose text is not edited carries its label; `nabu show`, `nabu status
SOURCE` and `nabu list SOURCE` state every source's. `--quality
edited,transcribed` keeps only the sources of those qualities and
`--min-quality transcribed` those at that rung or better, on search and
the concordance alike; the assistant's tools take `quality` and
`min_quality`, and Nabu Server's Search and Concordance screens offer the
same choice.

```
$ bin/nabu search "materia medica" --lang lat --quality edited,transcribed
$ bin/nabu concord virtus --min-quality corrected-ocr
```

Your own material — scanned grammars, offprints, notes against any
passage — and the commands that keep the collection itself in order
(enabling and syncing shelves, health checks, rebuilds, backups, moving
the library to another machine, the long runs) are on
[Running a library]({{ '/running/' | relative_url }}).

These instruments read best in use. The
[Examples]({{ '/examples/' | relative_url }}) put them in the hands of a
classicist, a papyrologist, an assyriologist and others — real sessions, end
to end — and each [research desk]({{ '/axis/' | relative_url }}) then gathers
the commands, shelves and terminal setup for one field.

