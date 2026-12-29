---
title: Home
permalink: /
description: >-
  Nabu gathers openly licensed digital corpora of the ancient world into one
  local, searchable, citable library, with a read-only interface for AI tools.
---

**A library of the ancient world that lives on your own computer.** Nabu
downloads freely licensed ancient texts — Homer, the Bible, cuneiform
tablets, the Chinese classics and far more — and lets you search them all
at once, offline. It is made for scholars, students and anyone who reads
old languages: look up a word such as μῆνις, the first word of the *Iliad*,
and every passage that uses it comes back with an exact citation and the
license it is held under.

<div class="doors">
<section class="door">
<p class="door-title">What does it hold for my field?</p>
<p>The library is arranged as {{ site.data.desks | size }} research
<a href="{{ '/glossary/' | relative_url }}#desk">desks</a>,
one for each field. The table below names the main holdings; each
<a href="{{ '/axis/' | relative_url }}">desk page</a> lists its shelves,
their licences and the commands that read them.</p>
</section>
<section class="door">
<p class="door-title">Try it without installing</p>
<p>See what a search, a passage, a dictionary entry and a concordance
look like on the <a href="{{ '/examples/' | relative_url }}">Examples</a>
page, or run the demo server with your AI assistant in one Docker
command on the <a href="{{ '/mcp/' | relative_url }}">Assistant</a>
page.</p>
</section>
<section class="door">
<p class="door-title">Install</p>
<p>The <a href="{{ '/quickstart/' | relative_url }}">Quickstart</a> takes
you from download to your first search in about ten minutes, on macOS,
Linux or Windows. Prefer a browser? Once it is installed, one command
opens the library in your web browser:
<a href="{{ '/server/' | relative_url }}">Nabu Server</a>.</p>
</section>
</div>

## What it holds, by field

| Field | Main holdings | Desks |
|---|---|---|
| Greek and Latin | Homer and the Greek canon, the Latin classics, the documentary papyri of Egypt, the Latin inscriptions of the Roman empire, the inscriptions of pre-Roman Italy and Sicily | [Classicist]({{ '/axis/classical/' | relative_url }}), [Papyrologist-Epigraphist]({{ '/axis/epigraphy/' | relative_url }}), [Italicist]({{ '/axis/italic/' | relative_url }}) |
| The Bible and its versions | the Masoretic Hebrew Bible with its Targums and Peshitta; the New Testament in its editions, manuscripts and early versions side by side; a millennium of Syriac | [Biblical scholar]({{ '/axis/biblical/' | relative_url }}), [Hebraist]({{ '/axis/hebrew/' | relative_url }}), [Syriacist]({{ '/axis/syriac/' | relative_url }}) |
| The ancient Near East and Egypt | cuneiform tablets and the CDLI catalog of cuneiform, the Hittite tablet corpus, the Ugaritic tablets, three millennia of Egyptian sentences | [Assyriologist]({{ '/axis/cuneiform/' | relative_url }}), [Hittitologist]({{ '/axis/hittite/' | relative_url }}), [Egyptologist]({{ '/axis/egyptian/' | relative_url }}) |
| South and Central Asia | the Sanskrit tradition and the Pali canon, the classical Tamil canon with its commentators and the stone record of South India, the Sikh scripture, the Tibetan Buddhist canon, the Middle Iranian and Tocharian manuscripts of the Silk Road | [Indologist]({{ '/axis/indic/' | relative_url }}), [Buddhologist]({{ '/axis/buddhist/' | relative_url }}), [Tibetologist]({{ '/axis/tibetan/' | relative_url }}), [Iranologist]({{ '/axis/iranian/' | relative_url }}) |
| East Asia | the classical Chinese library with the Buddhist canon, the Korean dynastic records, the Japanese classical and public-domain libraries, the *Secret History of the Mongols* | [Sinologist]({{ '/axis/sinitic/' | relative_url }}), [Koreanist]({{ '/axis/korean/' | relative_url }}), [Japanologist]({{ '/axis/japonic/' | relative_url }}), [Mongolist]({{ '/axis/mongolic/' | relative_url }}) |
| The Islamicate and Turkic world | the Islamicate library in Arabic and Persian, the Turkic manuscripts of the Silk Road | [Arabist]({{ '/axis/arabic/' | relative_url }}), [Turkologist]({{ '/axis/turkic/' | relative_url }}) |
| Medieval and early modern Europe | Old English poetry and the first printed books in English, French from the *Chanson de Roland* to the *Encyclopédie*, the medieval lyric of Galicia, the Slavic shelves from Old Church Slavonic to the Balkan oral epic, the runestones of Scandinavia, the Uralic languages from the Old Hungarian codices to the Sámi and Samoyedic record | [Germanicist]({{ '/axis/germanic/' | relative_url }}), [Romanist]({{ '/axis/romance/' | relative_url }}), [Celticist]({{ '/axis/celtic/' | relative_url }}), [Slavicist]({{ '/axis/slavic/' | relative_url }}), [Uralicist]({{ '/axis/uralic/' | relative_url }}) |
| Further afield | the inscriptions of Southeast Asia and the palm-leaf lontars of Bali, the colonial record of the indigenous Americas, the Ajami manuscripts of Africa, the Polynesian languages in their first prints | [Southeast Asianist]({{ '/axis/sea/' | relative_url }}), [Americanist]({{ '/axis/americas/' | relative_url }}), [Africanist]({{ '/axis/africa/' | relative_url }}), [Pacific philologist]({{ '/axis/pacific/' | relative_url }}) |

Every desk, the comparative Indo-European, Ethiopic and Baltic desks among them, is listed
[below](#find-your-desk). Everything is stored as plain files plus SQLite
on the reader's own disk: it is searchable by word or by dictionary
[lemma]({{ '/glossary/' | relative_url }}#lemma), citable to the exact verse or tablet line, explicit about every
text's [licence]({{ '/glossary/' | relative_url }}#licence-class), and rebuildable from its canonical sources at any time.
Because the library also exposes a read-only
[Model Context Protocol server]({{ '/mcp/' | relative_url }}), the AI
assistants a researcher already uses can search, quote, and cite the
whole collection while remaining structurally unable to alter a letter
of it.

The project takes its name from the Mesopotamian god of scribes, patron of
the tablet house and divine custodian of Ashurbanipal's library. It is
neither a website nor a reading application: it is a pipeline and a database,
operated from the command line, and designed to outlive the services it
draws from. For reading, the same library also opens in your own browser
through [Nabu Server]({{ '/server/' | relative_url }}), served from your
computer alone.

## Find your desk

The collection is organized as {{ site.data.desks | size }} **research
desks** — scholarly hats, each gathering the shelves, instruments and
terminal setup for one tradition. Find yours:
{% for desk in site.data.desks %}
- **[{{ desk.persona }}]({{ '/axis/' | append: desk.slug | append: '/' | relative_url }})** — {{ desk.blurb }}.
{%- endfor %}


Each desk is a reader's-eye view of the same collection; the full directory,
with every desk's member shelves and recipes, is
[Research desks]({{ '/axis/' | relative_url }}).

## The holdings, in brief

{% assign census = site.data.census %}
{%- assign top1 = census.top_languages[0] %}
{%- assign top2 = census.top_languages[1] %}
{%- assign top3 = census.top_languages[2] %}
{%- assign name1 = site.data.language_notes[top1.code] | split: " — " | first %}
{%- assign name2 = site.data.language_notes[top2.code] | split: " — " | first %}
{%- assign name3 = site.data.language_notes[top3.code] | split: " — " | first %}
As of **{{ census.as_of }}**, the catalog records
**{{ census.documents_display }} documents** comprising
**{{ census.passages_display }} passages** in
{{ census.language_codes }} language codes across
{{ census.live_sources }} live sources — from proto-cuneiform
tablets of the late fourth millennium BCE to Meiji-era Japanese.
Searches read the **core library — {{ census.core_passages_display }}
passages** — by default; the printed books of 1500–1800
({{ census.print_passages_display }} passages in
{{ census.tiers.print.sources }} sources) form a separate
[print tier]({{ '/library/' | relative_url }}#the-two-tiers), searched with
`--tier print` or, with the core, `--tier all`.
**{{ name1 }} is the largest language on the shelves
({{ top1.millions }} million passages)**, ahead of {{ name2 }}
({{ top2.millions }} million) and {{ name3 }} ({{ top3.millions }}
million). Beneath every shelf runs the
**[lect]({{ '/glossary/' | relative_url }}#lect) layer**: historical-stage ladders, stage-aware search, and honest
reconstruction display through the
[nabu-lects](https://arvicco.github.io/nabu-lects) registry.
Together with **{{ census.dictionary_entries_display }} dictionary
entries** across {{ census.dictionary_shelves }} reference shelves and
**{{ census.gold_lemmas_m }} million [gold-standard]({{ '/glossary/' | relative_url }}#gold-and-silver) lemma annotations in
{{ census.gold_languages }} languages** (a further
{{ census.silver_lemmas_m }} million machine-suggested annotations are
carried at an honestly labelled silver tier). All
figures on this site are read from the live catalog, never estimated,
and carry the date on which they were read.

A survey of the collections is given on [The Library]({{ '/library/' | relative_url }})
page; the full attribution and licensing record is on
[Sources]({{ '/sources/' | relative_url }}).

{% include family_strip.html %}

## Recently on the shelves

The latest entries from the [News]({{ '/news/' | relative_url }}) page,
where every wave is told and dated:

<ul class="news-list">
{%- for post in site.posts limit: 3 %}
  <li>
    <span class="entry-date">{{ post.date | date: "%-d %B %Y" }}</span>
    <a href="{{ post.url | relative_url }}">{{ post.title }}</a>
    {%- if post.description %} — {{ post.description | strip_newlines | strip }}{% endif %}
  </li>
{%- endfor %}
</ul>

## A single verse, many witnesses

One illustration, pasted from a live run (24 December 2026; trimmed lines
are marked). A single Gospel citation rendered across the aligned
[witnesses]({{ '/glossary/' | relative_url }}#witness) — Greek editions and manuscripts, Latin, Gothic, Old Church
Slavonic, Old English, Coptic, Syriac, medieval Castilian and more — each
carrying its license label. The first line counts the registered
witnesses that attest this verse; a manuscript that breaks off before
it, or a witness to one epistle only, is named as not attesting it:

```
$ bin/nabu align "MARK 2.3"
MARK 2.3 — New Testament (parallel witnesses)
  30 of 375 witnesses attest this ref
  not attested at this ref: CNTR P1, CNTR P4, CNTR P5, … (the witnesses without Mark 2.3 trimmed)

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

… (Armenian, SBLGNT, the Clementine Vulgate, the four CCMH OCS codices, the Coptic and Church Slavonic Bibles, the TAGNT, Byzantine and Tischendorf texts trimmed)

SyrNT (Syriac, SEDRA) — Mark [syc]   license: nc
  urn:nabu:etcbc-syrnt:mark:2.3
    ܘܐܬܘ ܠܘܬܗ ܘܐܝܬܝܘ ܠܗ ܡܫܪܝܐ ܟܕ ܫܩܝܠܝܢ ܠܗ ܒܝܬ ܐܪܒܥܐ

CNTR 01 — GA 01 [grc]   license: attribution
  urn:nabu:cntr:01:mark.2.3
    και ερχονται φερο¯τεσ προσ αυτον παραλυτικον αιρομενον υπο δ

… (Streitberg's Gothic, Papyrus 88, Codex Alexandrinus, Vaticanus, Ephraemi, Bezae and the Freer Gospels trimmed)

Biblia Medieval Escorial I.i.6 (E6) — Escorial I.i.6 (E6) — Marcos [osp]   license: attribution
  urn:nabu:biblia-medieval:e6:mrk:2.3
    E troxieron le un paralitico | q<ue>l trayen quatro ombres.
…
```

Every result is a resolvable citation — a stable URN pointing into the local
catalog — rather than an unverifiable quotation. The same discipline governs
all of the [tools]({{ '/tools/' | relative_url }}): dictionary citations
resolve to live passages, intertext hits name the shared phrase, and every
surface carries its license class.

## Principles

- **License honesty.** Every ingested text keeps its upstream license,
  recorded per document and displayed on every surface. Roughly
  {{ site.data.census.redistributable_pct }}% of documents are
  public-domain or attribution-class; non-commercial and
  no-derivatives materials are handled under correspondingly stricter rules.
  See [Sources]({{ '/sources/' | relative_url }}).
- **Longevity over convenience.** Upstream projects restructure, lose
  funding, and disappear. The canonical layer is plain files under git; all
  databases are derived and rebuildable; texts an upstream deletes are
  retained, honestly labelled. Storage is deliberately boring: files, git,
  SQLite.
- **Citations, not summaries.** The unit of work is the citable passage.
  Search results, dictionary entries, alignment rows, and machine-readable
  exports all carry stable URNs.
- **Measured claims.** Corpus numbers are snapshots of one live
  installation, dated where they appear.

## Where to go next

- [The Library]({{ '/library/' | relative_url }}) — what is on the shelves:
  collections, periods, sizes, licenses.
- [Tools]({{ '/tools/' | relative_url }}) — the command-line instruments,
  organized by scholarly task.
- [Examples]({{ '/examples/' | relative_url }}) — what the answers look
  like: a search, a passage, a dictionary entry and a concordance set out
  as they read, and a walk-through for each field, from the classicist
  and the papyrologist to the Turkologist and the Uralicist, on its desk
  page.
- [How Nabu compares]({{ '/compare/' | relative_url }}) — Nabu beside
  Perseus and Scaife, Oracc, the TLG, Sketch Engine, CLTK and Logeion:
  what each does that the other does not.
- [Glossary]({{ '/glossary/' | relative_url }}) — the few house terms
  these pages use: lemma, gold and silver, lect, URN, witness, desk,
  licence class.
- [About]({{ '/about/' | relative_url }}) — what this project is, who it is
  for, and how it is built.
