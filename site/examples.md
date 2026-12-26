---
title: Examples
permalink: /examples/
description: >-
  What Nabu's answers look like: a search, a passage, a dictionary entry
  and a concordance set out as they read, the searches every field shares,
  and a walk-through for each field on its own desk page.
---

{% assign census = site.data.census -%}
Nabu is used from the command line, or through an AI assistant, so its
answers arrive as text in a terminal. This page shows what they look
like. ([Nabu Server]({{ '/server/' | relative_url }}) gives the same
answers in your web browser; each of the first four below names its
screen.) It opens with four of them set out as they would read on a page,
then the searches every field shares; the walk-throughs for one field
each, with real commands and output from live runs, are on that field's
[desk page]({{ '/axis/' | relative_url }}) and are listed at the
[end of this page](#walk-throughs-by-field). Nothing here is a mock-up;
trims are marked with ellipses.

## One word, four answers

Each of the four below was taken from a run against the full library on
**25 December 2026**; the command stands above it, exactly as typed in a
Nabu checkout, and anything left out is said. All four follow one word,
μῆνις, “wrath”, the first word of the *Iliad*, and every text shown is
public domain or held under an attribution licence. The same commands
work in your own library once it holds these sources
([Quickstart]({{ '/quickstart/' | relative_url }})); an assistant reaches
them through the [Assistant]({{ '/mcp/' | relative_url }}) page's tools.

### A search

A phrase search across every Greek text in the library. Accents and
capitals do not matter in the query; the hit shows the text as the
edition prints it, with the matched word marked. The filter keeps texts
held under an attribution licence.

<p class="command-line">Command: <code class="command">bin/nabu search "μῆνιν ἄειδε" --license attribution --limit 4</code></p>
<p class="command-line">In Nabu Server: the <a href="{{ '/server/' | relative_url }}#search">Search</a> screen, with <code>μῆνιν ἄειδε</code> in the box (the screen shows up to twenty hits and has no licence filter, so its list runs longer).</p>

<div class="result result-search">
<ol class="hits">
<li><span class="text"><mark>Μῆνιν</mark> ἄειδε θεὰ Πηληϊάδεω Ἀχιλῆος</span><br>
<span class="urn">urn:cts:greekLit:tlg0012.tlg001.cllg-grc1:1.1</span> <span class="label">grc</span></li>
<li><span class="text"><mark>μῆνιν</mark> ἄειδε θεὰ Πηληϊάδεω Ἀχιλῆος</span><br>
<span class="urn">urn:cts:greekLit:tlg0012.tlg001.perseus-grc2:1.1</span> <span class="label">grc</span></li>
<li><span class="text"><mark>Μῆνιν</mark> ἄειδε μαθὼν καὶ Μῆνιν ἄειδε διδάξας,</span><br>
<span class="urn">urn:cts:greekLit:tlg7052.tlg003.cllg-grc1:145.1</span> <span class="label">grc</span></li>
<li><span class="text">" <mark>μῆνιν</mark> ἄειδε θεά".</span><br>
<span class="urn">urn:nabu:glaux:1168-001:1027791</span> <span class="label">grc</span></li>
</ol>
<p class="result-note">4 hits. The earliest-composed text holding these
words as one phrase leads (the work itself before the later texts that
quote it); the rest keep their rank.</p>
</div>

Each hit is a URN, a stable address in the library: the first two are
the *Iliad* in two editions, the last two are later texts quoting it.
Any URN opens with `bin/nabu show`, as below.

### A passage

One line read by its URN. The passage comes with everything the library
knows about it: the work and its author, the source and the licence it is
held under, the upstream revision it was taken from, the language stage
and the date of composition.

<p class="command-line">Command: <code class="command">bin/nabu show urn:cts:greekLit:tlg0012.tlg001.perseus-grc2:1.1</code></p>
<p class="command-line">In Nabu Server: the <a href="{{ '/server/' | relative_url }}#read">Read</a> screen, with the URN in the box, or <em>Read in context</em> on the search hit.</p>

<div class="result result-passage">
<p class="passage">μῆνιν ἄειδε θεὰ Πηληϊάδεω Ἀχιλῆος</p>
<p class="urn">urn:cts:greekLit:tlg0012.tlg001.perseus-grc2:1.1 <span class="label">grc</span></p>
<dl>
<dt>Document</dt><dd><em>Iliad</em> (urn:cts:greekLit:tlg0012.tlg001.perseus-grc2)</dd>
<dt>Author</dt><dd>Homer</dd>
<dt>Source</dt><dd>perseus-greek</dd>
<dt>Licence</dt><dd><span class="label">attribution</span></dd>
<dt>Revision</dt><dd>1</dd>
<dt>Upstream</dt><dd>pin daa9bbe6fd77, last synced 2026-12-12 (retrieval date not recorded)</dd>
<dt>Language stage</dt><dd>grc:cla, Classical Greek (probable; a rule for the source, an approximation)</dd>
<dt>Date</dt><dd>800–701 BCE, date of composition, from the GLAUx concordance</dd>
<dt>The same work</dt><dd>10 other holdings, each with its URN; among them three further editions, translations into Polish, Arabic and English, and papyrus witnesses</dd>
</dl>
<p class="result-note">Left out here: the load record (when the passage
entered this library) and the list of the ten other holdings.</p>
</div>

With `--parallel`, the same command sets the Greek beside the Perseus
English translation, line by line where the translation allows it.

### A dictionary entry

The word looked up in Liddell–Scott–Jones, *A Greek-English Lexicon*.
The entry prints whole, and every citation in it that points at a text
the library holds is resolved to that passage's URN, so the cited line
can be opened.

<p class="command-line">Command: <code class="command">bin/nabu define μῆνις --dictionary lsj</code></p>
<p class="command-line">In Nabu Server: the <a href="{{ '/server/' | relative_url }}#dictionary">Dictionary</a> screen, with <code>μῆνις</code> in the box; the LSJ entry comes first among the Greek dictionaries, every citation in it a link into Read.</p>

<div class="result result-entry">
<p><strong>μῆνις</strong> <span class="label">grc</span> — A Greek-English Lexicon (Liddell-Scott-Jones) <span class="label">attribution</span><br>
<span class="urn">urn:nabu:dict:lsj:n67485</span></p>
<p>Gloss: <strong>wrath</strong></p>
<p>μῆνις, Dor. and Aeol. μᾶν-, ἡ, gen.<br>
A. μήνιος Pl. R. 390e, later μήνιδος Ael. Fr. 80, Them. Or. 22.265d,
Jul. Or. 2.50b, AP 9.168 (Pall.):—wrath; from Hom. downwds. freq. of the
wrath of the gods, Il. 5.34, al., A. Ag. 701 (lyr.), Pl. Lg. 880e,
Men. 585; μῆνιν ἔχειν ἀπὸ θεοῦ Vett. Val. 184.3; μ. χθονίων Pi. P. 4.159;
also of the dead worshipped as heroes, τοῖσι μ. κατέσκηψε Ταλθυβίου
Hdt. 7.134, cf. 137; μ. τῶν τετελευτηκότων Pl. Hp.Ma. 282a; of injured
parents, A. Ag. 155 (lyr.), Ch. 294; of suppliants, Id. Eu. 234, cf.
E. Heracl. 762 (lyr.): but also, generally, of the wrath of Achilles,
Il. 1.1, al., cf. Alc. Supp. 10.7; of the revengeful temper of a people,
Hes. Sc. 21, Hdt. 7.229: c. gen. objecti, ὅτου . . μ. τοσήνδε πράγματος
στήσας ἔχεις S. OT 699: in pl., Αἰήταο μήνιες A.R. 4.1205.</p>
<p class="meta">Resolved citations, each a passage held in this library:</p>
<dl>
<dt>Pl. R. 390e</dt><dd class="urn">urn:cts:greekLit:tlg0059.tlg030.cllg-grc1:390e</dd>
<dt>Ael. Fr. 80</dt><dd class="urn">urn:cts:greekLit:tlg0545.tlg004.1st1K-grc1:80</dd>
<dt>Them. Or. 22.265d</dt><dd class="urn">urn:cts:greekLit:tlg2001.tlg022.cllg-grc1:265d</dd>
<dt>Il. 5.34</dt><dd class="urn">urn:cts:greekLit:tlg0012.tlg001.cllg-grc1:5.34</dd>
<dt>A. Ag. 701</dt><dd class="urn">urn:cts:greekLit:tlg0085.tlg005.1st1K-grc1:701</dd>
<dt>Pl. Lg. 880e</dt><dd class="urn">urn:cts:greekLit:tlg0059.tlg034.cllg-grc1:880e</dd>
<dt>Pi. P. 4.159</dt><dd class="urn">urn:cts:greekLit:tlg0033.tlg002.cllg-grc1:4.159</dd>
<dt>Hdt. 7.134</dt><dd class="urn">urn:cts:greekLit:tlg0016.tlg001.cllg-grc1:7.134</dd>
<dt>Pl. Hp.Ma. 282a</dt><dd class="urn">urn:cts:greekLit:tlg0059.tlg025.cllg-grc1:282a</dd>
<dt>A. Ag. 155</dt><dd class="urn">urn:cts:greekLit:tlg0085.tlg005.1st1K-grc1:155</dd>
<dt>Ch. 294</dt><dd class="urn">urn:cts:greekLit:tlg0085.tlg006.1st1K-grc1:294</dd>
<dt>Id. Eu. 234</dt><dd class="urn">urn:cts:greekLit:tlg0085.tlg007.1st1K-grc1:234</dd>
</dl>
<p class="result-note">… and 5 more (<code>--long</code> shows all).</p>
</div>

Without `--dictionary`, the same lookup answers from every Greek
dictionary the library holds, each entry under its own licence.

### A concordance

Every line holding the word, with the word in a fixed column and its
context to either side, so usage can be read down the page. This one is
limited to the Perseus Greek texts.

<p class="command-line">Command: <code class="command">bin/nabu concord μῆνιν --source perseus-greek --limit 8</code></p>
<p class="command-line">In Nabu Server: the <a href="{{ '/server/' | relative_url }}#concordance">Concordance</a> screen, with <code>μῆνιν</code> in the box and <code>perseus-greek</code> as the source.</p>

<div class="result result-concordance">
<div class="kwic-wrap">
<table class="kwic">
<tbody>
<tr><td class="left">ἔμμεναι. ἀλλʼ οὐ θήν τοι ἀδευκέα</td><td class="key">μῆνιν</td><td>ἀέξω,</td><td class="urn">urn:cts:greekLit:tlg0001.tlg001.perseus-grc2:1.1339</td></tr>
<tr><td class="left">στεῦται ἀμειλίκτοιο Διὸς θυμαλγέα</td><td class="key">μῆνιν</td><td></td><td class="urn">urn:cts:greekLit:tlg0001.tlg001.perseus-grc2:3.337</td></tr>
<tr><td class="left"></td><td class="key">μῆνιν</td><td>ἐμᾷ χθονὶ κεύθειν·</td><td class="urn">urn:cts:greekLit:tlg0006.tlg004.perseus-grc2:762</td></tr>
<tr><td class="left"></td><td class="key">μῆνιν</td><td>θυγατρὸς ἀνοσίων νυμφευμάτων,</td><td class="urn">urn:cts:greekLit:tlg0006.tlg012.perseus-grc2:1261</td></tr>
<tr><td class="left"></td><td class="key">μῆνιν</td><td>δʼ ἔσχες μεγάλας</td><td class="urn">urn:cts:greekLit:tlg0006.tlg014.perseus-grc2:1355</td></tr>
<tr><td class="left">… ὑμετέρην κακότητα, μή τι θεοῖς τούτων</td><td class="key">μῆνιν</td><td>ἐπαμφέρετε. αὐτοὶ γὰρ τούτους ηὐξήσατε…</td><td class="urn">urn:cts:greekLit:tlg0007.tlg007.perseus-grc2:30.6</td></tr>
<tr><td class="left">…λλον ἐπὶ τοῖς ἱεροῖς προφαίνεσθαι θεῶν</td><td class="key">μῆνιν</td><td>ἱλασμοῦ καὶ χαριστηρίων δεομένην.</td><td class="urn">urn:cts:greekLit:tlg0007.tlg011.perseus-grc2:7.5</td></tr>
<tr><td class="left">…ίαν καὶ τὴν δόξαν αὐτοῦ προεμένων, εἰς</td><td class="key">μῆνιν</td><td>ἀνῆγε Διονύσου καὶ νέμεσιν. ἦν δὲ Θηβα…</td><td class="urn">urn:cts:greekLit:tlg0007.tlg047.perseus-grc2:13.3</td></tr>
</tbody>
</table>
</div>
<p class="result-note">8 lines of 98 matching passages (keyword in the
edition's own text; corpus order).</p>
</div>

The lines come from Apollonius' *Argonautica*, Euripides' *Heracleidae*,
*Electra* and *Helen*, and Plutarch's *Solon*, *Camillus* and
*Alexander*. With `--lemma μῆνις` the concordance
finds every inflected form of the word instead of one spelling, and
`--out` writes all the lines to a file with a licence manifest beside it.

These four are a small part of the tools: alignment of one verse across
its witnesses, etymology, intertext, places, dates and kinds of text, and
exports for analysis are described on [Tools]({{ '/tools/' | relative_url }}).
How to cite what you find is on [Cite and reuse]({{ '/cite/' | relative_url }}).

## Typing a citation loosely

A citation typed from memory rarely arrives clean. `clarify` resolves
what it can and offers the nearest readings for the rest; a doubled
letter or a swapped pair still reaches the work (live run of 27
November 2026):

```
$ bin/nabu clarify "Aenied 1.1"
candidates (4):
  Aeneid  [document · fuzzy]  urn:cts:latinLit:phi0690.phi003.perseus-eng2  perseus-latin [eng · attribution]
    → urn:cts:latinLit:phi0690.phi003.perseus-eng2:1.1
…
```

## Searching by meaning

*Built September 2026; live run of 11 October 2026.*

The semantic search layer answers a question no word index can: *where
else does the library say this?* — same thought, different words.
`search --similar <urn>` anchors on any passage of the literary core and
returns its nearest same-language neighbors — another edition's copy of
the same line, a quotation drifted by memory, a paraphrase — ranked and
banded *close / near / loose*, with the embedding model named on every
page so a statistical match is never mistaken for a curated alignment.
The same lane serves AI conversation through the MCP server's
`similar_to` parameter. It runs on a local vector store you build once
with `nabu embed` and top up incrementally after every sync; no text
ever leaves your machine. Anchor on the first line of the *Aeneid*:

```
$ bin/nabu search --similar urn:cts:latinLit:phi0690.phi003.perseus-lat2:1.1 --limit 5
similar to urn:cts:latinLit:phi0690.phi003.perseus-lat2:1.1 [lat] — model multilingual-e5-base, same-language only (…)
urn:nabu:croala:marul-mar-dante:C190.l75  (close)  — Principium operis Dantis Aligerii de Fluentino sermone in Latinum conuersum, versio electronica
  Arma, uirum cecini Troię qui primus ab oris
urn:nabu:digiliblt:dlt000423:1  (close)  — Priscianus — Partitiones
  ‛Arma uirumque cano Troiae qui primus ab oris '
urn:nabu:digiliblt:dlt000083:234  (close)  — Censorinus (ps.) — Fragmentum Censorini(epitoma disciplinarum)
  Arma virumque cano Troiae qui primus ab oris:
…
5 neighbors (banded semantic similarity — never a curated alignment; nabu align serves those)
```

The first neighbor is the find: a Croatian humanist's Latin version of
Dante, on the CroALa shelf, quoting Vergil's opening with *cecini* for
*cano* — a quotation drifted by memory that no exact-phrase search would
catch — and the late-antique grammarians follow, Priscian parsing the line
word by word. The plain-language write-up is
[embed.md](https://github.com/arvicco/nabu/blob/main/docs/embed.md).

## Composing the layers

*Added August 2026, live runs of 12 August — the place, script, sign, and
dating layers answering one question together.*

The library's layers — places as identities, writing systems, sign
readings, dates — long had desks of their own; since August 2026 they
compose in search. Ask for a common word at one findspot, by identity
rather than spelling, and get the same page every time (`--scan` walks
the filtered documents in corpus order — deterministic, never sampled):

```
$ bin/nabu search lugal --place Girsu --scan --limit 5
urn:nabu:oracc:dcclt:P217451:f.1 [sux]
  {d}nisaba [lugal]-ušumgal dub-sar ensi₂ lagaš{ki}
urn:nabu:oracc:epsd2-admin-ur3:P100144:o.1 [sux]
  3(aš) 4(barig) še gur [lugal]
…
5 hits (… corpus-order scan of the filtered set (--scan))
note: place: "Girsu" → cigs:GIR = pleiades:912855 = cdli-provenience:88 = geonames:93976 (identity refs + name match)
```

The note is the point: "Girsu" resolved to the place's *identities*
across four gazetteers (the crosswalk the [Places]({{ '/layers/' |
relative_url }}) page describes), so tablets citing any of those refs —
in any spelling — answer, alongside plain name matches. The place card
shows the same equivalences:

```
$ bin/nabu place cigs:GIR
Girsu, cigs:GIR — 31.56, 46.18
  = cdli-provenience:88 = geonames:93976 = pleiades:912855
  axis holdings (place_ref — adapter-asserted + registry decisions): 19226 oracc
```

A cuneiform sign searches as itself — its reading values expand into one
query, and each hit brackets the value it matched:

```
$ bin/nabu search --sign 𒊬 --lang sux --limit 3
sign: 𒊬  SAR — 26 reading values: e₁₄ kiri₆ ma₄ mu₂ mud₆ … and 14 more
urn:nabu:etcsl:0.2.06:31 [sux]
  cubur-e cu [mu2]
```

Writing systems are a search cut (`--script ogam` for the Ogham stones,
`--script grek` for Greek-alphabet Gaulish), and so is geography —
`--within 59.86,17.64,30` walks the runestones raised within 30 km of
Uppsala. Every one of these composes with the date window, genre facets,
license classes, and lect filters (`--lect lat:med` keeps a query inside
Medieval Latin).

## Walk-throughs by field

Each field's walk-through now stands on its own desk page, beside that
desk's shelves, instruments and commands. The list below keeps one entry
for each, under the heading it had on this page, so a link to it still
lands here and points on.

### For the classicist

λόγος within five words of θεός, a proximity search that knows lemmas,
across every Greek shelf: on the
[Classical desk]({{ '/axis/classical/' | relative_url }}#for-the-classicist).

### For the Latinist, across a millennium and three tiers

One lemma, *gratia*, answered on gold, silver and scholar-curated
annotation, each labelled, and a filter for Medieval Latin: on the
[Classical desk]({{ '/axis/classical/' | relative_url }}#for-the-latinist-across-a-millennium-and-three-tiers),
linked from the [Romance desk]({{ '/axis/romance/' | relative_url }}).

### For the papyrologist

Fragment search for damaged texts, typed with the edition's brackets, and
the papyri's dates and places as filters: on the
[Epigraphy desk]({{ '/axis/epigraphy/' | relative_url }}#for-the-papyrologist).

### For the sinologist

The six dragons of the *Yijing* found across three corpora, and the
character 龍 from modern readings back to Old Chinese: on the
[Sinitic desk]({{ '/axis/sinitic/' | relative_url }}#for-the-sinologist).

### For the slavist

One verse of Mark across the Old Church Slavonic codices, and the
Primary Chronicle's first line collated across its witnesses: on the
[Slavic desk]({{ '/axis/slavic/' | relative_url }}#for-the-slavist).

### For the comparativist

богъ walked back to its Indo-European root, and the cognates shared by
the Gothic and Old Church Slavonic New Testaments: on the
[Etymology desk]({{ '/axis/etym/' | relative_url }}#for-the-comparativist).

### For the Old English scholar

The formula miner on the Anglo-Saxon Poetic Records, with the riddles'
refrain *saga hwæt ic hatte*: on the
[Germanic desk]({{ '/axis/germanic/' | relative_url }}#for-the-old-english-scholar).

### For the assyriologist

A state letter of the Assyrian archives with its facing English, and a
royal inscription drawn at random: on the
[Cuneiform desk]({{ '/axis/cuneiform/' | relative_url }}#for-the-assyriologist).

### For the hittitologist

A lemma search over the Hittite tablets and the word for water traced to
its Indo-European root: on the
[Hittite desk]({{ '/axis/hittite/' | relative_url }}#for-the-hittitologist).

### For the biblical scholar

One verse of the New Testament across every witness that attests it,
and Genesis 1.1 across the Hebrew, Greek, Latin, Aramaic and Syriac: on the
[Biblical desk]({{ '/axis/biblical/' | relative_url }}#for-the-biblical-scholar).

### For the Egyptologist

The word *ꜥnḫ* followed from hieroglyphic through demotic to Coptic, with
the sign card, the Coptic dialects, the magical texts, persons and the
copyists' colophons: on the
[Egyptian desk]({{ '/axis/egyptian/' | relative_url }}#for-the-egyptologist).

### For the student of pre-Roman Italy

The Fibula Praenestina, the Iguvine Tables, an Etruscan glossary entry
and an Oscan etymology: on the
[Italic desk]({{ '/axis/italic/' | relative_url }}#for-the-student-of-pre-roman-italy).

### For the Hebraist

The Masoretic text held byte for byte, Genesis 1.1 across seven
witnesses, and the rabbinic shelves: on the
[Hebrew desk]({{ '/axis/hebrew/' | relative_url }}#for-the-hebraist).

### For the southeast asianist

A blind draw from the Old Khmer inscriptions: the hell-and-heaven gallery
of Angkor Wat. On the
[Southeast Asia desk]({{ '/axis/sea/' | relative_url }}#for-the-southeast-asianist).

### For the Byzantinist

A scribe's colophon followed from manuscript to manuscript, in the
scribe's spelling and the editors' text: on the
[Classical desk]({{ '/axis/classical/' | relative_url }}#for-the-byzantinist).

### For the Arabist

Lane's *Lexicon* answering by root and form: on the
[Arabic desk]({{ '/axis/arabic/' | relative_url }}#for-the-arabist).

### For the epigrapher of the German lands

A grave slab of 1625 from *Die Deutschen Inschriften*, cited by its
catalogue number: on the
[Epigraphy desk]({{ '/axis/epigraphy/' | relative_url }}#for-the-epigrapher-of-the-german-lands).

### For the Turkologist

Tonyukuk's inscription in the runiform script, the word for sky and god,
and the same word in Cuman six centuries later: on the
[Turkic desk]({{ '/axis/turkic/' | relative_url }}#for-the-turkologist).

### For the Germanist

The Lord's Prayer in Old High German, Old Saxon, Old English and Old
Icelandic, a lemma across dialect spellings, and Tatian beside its
Latin: on the
[Germanic desk]({{ '/axis/germanic/' | relative_url }}#for-the-germanist).

### For the Scandinavist

A line of Njáls saga in the reading edition and as the scribe of
Möðruvallabók wrote it, and *konungr* across Norwegian and Icelandic
hands: on the
[Germanic desk]({{ '/axis/germanic/' | relative_url }}#for-the-scandinavist).

### For the Uralicist

*vaka vanha Väinämöinen* searched and counted in the Old Poems of the
Finnish People, and one song opened whole: on the
[Uralic desk]({{ '/axis/uralic/' | relative_url }}#for-the-uralicist).

### For the Celticist

Bread followed from the Old Cornish glossary through the Old Irish
glosses and the Book of the Anchorite to a Gaulish dedication on stone:
on the
[Celtic desk]({{ '/axis/celtic/' | relative_url }}#for-the-celticist).

### One word in three canons: dharma, dhamma, ཆོས

*dharma* followed through the Sanskrit, Pāli and Tibetan canons, one
sentence found in each: on the
[Buddhist desk]({{ '/axis/buddhist/' | relative_url }}#one-word-in-three-canons-dharma-dhamma-ཆོས),
linked from the [Indic]({{ '/axis/indic/' | relative_url }}) and
[Tibetan]({{ '/axis/tibetan/' | relative_url }}) desks.

## If your field is not here

The walk-throughs sample the disciplines the library serves; they are not
the whole of it. The desk index at [Research desks]({{ '/axis/' | relative_url }})
covers all {{ census.desks }} — the Koreanist, the Iranologist, the
Mongolist and the Americanist among those with no walk-through yet —
each with its own member shelves, instruments and commands.
