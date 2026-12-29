---
title: Research desks
permalink: /axis/
description: >-
  The 32 research desks of the Nabu library — tags over the
  source list, each a scholarly hat with its own shelves, instruments
  and commands.
---

The library is one flat list of corpora (the shelf map is
[The Library]({{ '/library/' | relative_url }}); the code-per-language
table is [Languages]({{ '/languages/' | relative_url }})). This page is
the other view of the same sources: the **research desks**
(the CLI calls them axes) — scholarly hats, each worn to work one
tradition.

A desk is **not a folder**. It is a **tag** over the source list, and a
source wears every tag it serves — the Vulgate sits at the Classicist's
desk for its Latin and at the Biblical scholar's for its scripture; the
UD treebanks answer to nine desks at once. Multi-membership is the point,
not an accident to be tidied away. The full rationale, with the
dual-tagging and whole-source-membership rulings, is
[docs/axes.md](https://github.com/arvicco/nabu/blob/main/docs/axes.md).

Each desk below leads with its **persona** — the hat's one-line
self-description, printed verbatim by `nabu axis` — and links to its own
page, where the member shelves, live holdings, instruments, CLI recipes
and terminal setup live.

Under each desk a size line sums its public sources: their documents,
passages and dictionary entries, the disk their downloaded files
take, and a measured sync time — for each source, the longest fetch
and the longest load recorded on the machine that publishes this
site, added up. A source shared by two desks counts at both. The
time is a guide to what a first `nabu sync` of the desk costs, not a
promise: a network, a disk and a paced crawl's slices all move it.

New here? The [Quickstart]({{ '/quickstart/' | relative_url }}) sets up the library in minutes.

## Field finder

Each field's desk, the languages it holds most of, its main holdings,
and one command to try first (read from the live catalogue on
29 December 2026; a desk whose shelves are not synchronized on the
machine that publishes this site shows a dash).

| Desk | Languages | Main holdings | Try |
|---|---|---|---|
| [Classicist]({{ '/axis/classical/' | relative_url }}) | `grc`, `lat`, `eng` | Perseus Digital Library · Open Greek and Latin · GLAUx | `nabu align "MARK 2.3"` |
| [Romanist]({{ '/axis/romance/' | relative_url }}) | `lat`, `cat`, `fra` | Base de français médiéval · Biblia Medieval · Cantigas Medievais Galego-Portuguesas | `nabu search chevalier --lang fro` |
| [Papyrologist-Epigraphist]({{ '/axis/epigraphy/' | relative_url }}) | `lat`, `grc`, `mul` | Papyri.info · EDR · EDCS | `nabu place Segesta` |
| [Slavicist]({{ '/axis/slavic/' | relative_url }}) | `sl`, `srp`, `be` | Serbian Wikisource · IMP · eLektire | `nabu align "MARK 2.3" --collate` |
| [Germanicist]({{ '/axis/germanic/' | relative_url }}) | `en`, `ang`, `ita` | ASPR · DOEC · ReA | `nabu show urn:nabu:aspr:A4.1:1` |
| [Celticist]({{ '/axis/celtic/' | relative_url }}) | `cy`, `gle`, `cym` | Welsh Prose 1300–1425 · Breton Wikisource · CELT | `nabu show urn:nabu:ogham:e-dev-001 --parallel` |
| [Italicist]({{ '/axis/italic/' | relative_url }}) | `ett`, `eng`, `grc` | I.Sicily · OpenEtruscan · CEIPoM | `nabu search --lemma precor --axis italic` |
| [Comparative Indo-Europeanist]({{ '/axis/etym/' | relative_url }}) | `xcl`, `hun`, `ine` | StarLing / Tower of Babel · Calfa · Wiktionary Hungarian | `nabu etym богъ --lang chu` |
| [Biblical scholar]({{ '/axis/biblical/' | relative_url }}) | `hbo`, `grc`, `gez` | Sefaria · Biblia Medieval · Digital Syriac Corpus | `nabu align "MARK 2.3"` |
| [Hebraist]({{ '/axis/hebrew/' | relative_url }}) | `heb`, `hbo`, `grc` | Sefaria · Princeton Geniza Project · Dicta | `nabu show urn:nabu:oshb:gen:1.1` |
| [Syriacist]({{ '/axis/syriac/' | relative_url }}) | `syc`, `gez`, `ara-Syrc` | Digital Syriac Corpus · Sedra · Peshitta OT incl. deuterocanon | `nabu align "GEN 1.1"` |
| [Ethiopicist]({{ '/axis/ethiopic/' | relative_url }}) | `gez`, `syc`, `ara` | TraCES · Beta maṣāḥǝft Works · THEOT | `nabu show urn:nabu:betamasaheft-works:LIT2711Mark:1.1` |
| [Arabist]({{ '/axis/arabic/' | relative_url }}) | `ara`, `grc`, `xna` | OpenITI · Princeton Geniza Project · The Arabic Lexicon | `nabu show urn:nabu:openiti:0792Hafiz.Muntasab.PDL00074-per1` |
| [Hittitologist]({{ '/axis/hittite/' | relative_url }}) | `hit`, `akk`, `xhu` | TLHdig · Glossed Hittite Texts with German Translation · ACLT | `nabu search --lemma kuiš --lang hit --axis hittite` |
| [Assyriologist]({{ '/axis/cuneiform/' | relative_url }}) | `sux`, `akk`, `qpn` | ORACC · CDLI · eBL Fragmentarium | `nabu show --random --source oracc` |
| [Egyptologist]({{ '/axis/egyptian/' | relative_url }}) | `egy`, `cop`, `ger` | AES · Coptic Scriptorium corpora · Elephantine | `nabu search ⲛⲟⲩⲧⲉ --lang cop --loans grc` |
| [Iranologist]({{ '/axis/iranian/' | relative_url }}) | `sux`, `akk`, `fas` | ORACC · CDLI · Ganjoor | `nabu search mazda --lang ave` |
| [Indologist]({{ '/axis/indic/' | relative_url }}) | `san`, `pli`, `pan` | MITRA-parallel · Project Madurai · Digital Corpus of Sanskrit | `nabu define amsa` |
| [Buddhologist]({{ '/axis/buddhist/' | relative_url }}) | `pli`, `xct`, `san` | CBETA · MITRA-parallel · rKTs Kanjur e-texts | `nabu search dharma --axis buddhist` |
| [Tibetologist]({{ '/axis/tibetan/' | relative_url }}) | `bod`, `xct`, `san` | MITRA-parallel · rKTs Kanjur e-texts · Digital Derge Tengyur | `nabu list --axis tibetan` |
| [Koreanist]({{ '/axis/korean/' | relative_url }}) | `lzh`, `ko`, `jpn` | Open Korean Historical Corpus · 승정원일기 · 조선왕조실록 원문 | `nabu list --axis korean` |
| [Southeast Asianist]({{ '/axis/sea/' | relative_url }}) | `okz`, `kaw`, `mkh-pro` | DHARMA Nusantara philology · DHARMA Corpus des inscriptions khmères · OBI | `nabu list --axis sea` |
| [Sinologist]({{ '/axis/sinitic/' | relative_url }}) | `zho`, `lzh`, `ltc` | CBETA · Kanripo · MITRA-parallel | `nabu char 棄` |
| [Japanologist]({{ '/axis/japonic/' | relative_url }}) | `jpn`, `zho`, `lzh` | NDL 次世代デジタルライブラリー · Aozora Bunko 青空文庫 · EDRDG | `nabu char 天` |
| [Turkologist]({{ '/axis/turkic/' | relative_url }}) | `oui`, `ota`, `tut` | Wilkens · Wiktionary Ottoman Turkish · OttomanOCR-search | `nabu list --axis turkic` |
| [Mongolist]({{ '/axis/mongolic/' | relative_url }}) | `mnc`, `tut`, `cmg` | PD Manchu–Mongolic–Oirat reference shelf · Pentaglot Dictionary of Buddhist Terms · Street's Text of the Secret History of the Mongols | `nabu list --axis mongolic` |
| [Americanist]({{ '/axis/americas/' | relative_url }}) | `nci`, `sai`, `myn` | LANGAS · Guaman Poma, Nueva corónica y buen gobierno · Wiktionary Classical Nahuatl | `nabu list --axis americas` |
| [Africanist]({{ '/axis/africa/' | relative_url }}) | `bnt-pro`, `onw`, `ber-pro` | PD African-languages reference shelf · African Ajami Library · Wiktionary Proto-Bantu | `nabu list --axis africa` |
| [Balticist]({{ '/axis/baltic/' | relative_url }}) | `sme`, `et`, `rus` | ERAB · SKVR · GiellaLT dictionaries | `nabu list --axis baltic` |
| [Uralicist]({{ '/axis/uralic/' | relative_url }}) | `sme`, `et`, `rus` | ERAB · SKVR · GiellaLT corpora | `nabu list --axis uralic` |
| [Pacific philologist]({{ '/axis/pacific/' | relative_url }}) | `mri`, `poz-pro`, `map-pro` | eBible.org Pacific Bibles · Niupepa · Wiktionary Proto-Malayo-Polynesian | `nabu list --axis pacific` |
| [Librarian]({{ '/axis/local/' | relative_url }}) | `eng`, `phn`, `egy` | Local library | `nabu ingest ~/scans/vaillant-1950-manuel.pdf --collection slavistics` |

## The 32 desks

Jump to a desk: [classical](#classical) · [romance](#romance) · [epigraphy](#epigraphy) · [slavic](#slavic) · [germanic](#germanic) · [celtic](#celtic) · [italic](#italic) · [etym](#etym) · [biblical](#biblical) · [hebrew](#hebrew) · [syriac](#syriac) · [ethiopic](#ethiopic) · [arabic](#arabic) · [hittite](#hittite) · [cuneiform](#cuneiform) · [egyptian](#egyptian) · [iranian](#iranian) · [indic](#indic) · [buddhist](#buddhist) · [tibetan](#tibetan) · [korean](#korean) · [sea](#sea) · [sinitic](#sinitic) · [japonic](#japonic) · [turkic](#turkic) · [mongolic](#mongolic) · [americas](#americas) · [africa](#africa) · [baltic](#baltic) · [uralic](#uralic) · [pacific](#pacific) · [local](#local)

### classical

> The Classicist — Greek and Latin letters read whole, Homer to the late grammarians.

The Greco-Roman literary lane: the Perseus canons and First1KGreek, Diorisis, LSJ and Lewis & Short, the grc/lat treebanks, and the Vulgate wearing its Latin-literature hat beside its scripture one.

{% assign desk = site.data.sources.desks["classical"] -%}
{% if desk.sources == 0 %}*Size:* nothing to download — this desk's shelves hold a library's own material, filed locally.{% else %}*Size:* {{ desk.sources }} sources — {{ desk.documents_display }} documents, {{ desk.passages_display }} passages{% if desk.entries > 0 %}, {{ desk.entries_display }} dictionary entries{% endif %}{% if desk.canonical_display %}; {{ desk.canonical_display }} on disk{% endif %}{% if desk.sync_display %}; a full sync measured at {{ desk.sync_display }}{% endif %} ({{ site.data.sources.as_of }}).{% endif %}

[Open the classical desk]({{ '/axis/classical/' | relative_url }})

### romance

> The Romanist — the Latin-to-vernacular continuum, charter Latin to Roland to the troubadours.

The Latin-to-vernacular continuum: CroALa's medieval and neo-Latin opens the desk; late-antique prose, the MGH critical editions, and the Old French treebanks and texts join as their shelves land.

{% assign desk = site.data.sources.desks["romance"] -%}
{% if desk.sources == 0 %}*Size:* nothing to download — this desk's shelves hold a library's own material, filed locally.{% else %}*Size:* {{ desk.sources }} sources — {{ desk.documents_display }} documents, {{ desk.passages_display }} passages{% if desk.entries > 0 %}, {{ desk.entries_display }} dictionary entries{% endif %}{% if desk.canonical_display %}; {{ desk.canonical_display }} on disk{% endif %}{% if desk.sync_display %}; a full sync measured at {{ desk.sync_display }}{% endif %} ({{ site.data.sources.as_of }}).{% endif %}

[Open the romance desk]({{ '/axis/romance/' | relative_url }})

### epigraphy

> The Papyrologist-Epigraphist — reads what survives on stone, sherd, papyrus and tablet, lacunae and all.

Documentary corpora at the artifact grain: papyri, the Latin/Greek and Levantine and Sicilian inscription databases, the Continental Celtic, Italic and Tyrsenian editions, ogham stones, Hittite tablets — the shelves where fragment search and findspots earn their keep.

{% assign desk = site.data.sources.desks["epigraphy"] -%}
{% if desk.sources == 0 %}*Size:* nothing to download — this desk's shelves hold a library's own material, filed locally.{% else %}*Size:* {{ desk.sources }} sources — {{ desk.documents_display }} documents, {{ desk.passages_display }} passages{% if desk.entries > 0 %}, {{ desk.entries_display }} dictionary entries{% endif %}{% if desk.canonical_display %}; {{ desk.canonical_display }} on disk{% endif %}{% if desk.sync_display %}; a full sync measured at {{ desk.sync_display }}{% endif %} ({{ site.data.sources.as_of }}).{% endif %}

[Open the epigraphy desk]({{ '/axis/epigraphy/' | relative_url }})

### slavic

> The Slavicist — Cyril and Methodius to the damaskini, canon to vernacular.

Old Church Slavonic and its daughters: the OCS/Old Russian treebanks, the gospel and monument corpora, Freising, the Slovenian historical lane with PriLit's earliest narrative prose (1643–1866), Balkan damaskini, and the Church Slavonic dictionary shelves.

{% assign desk = site.data.sources.desks["slavic"] -%}
{% if desk.sources == 0 %}*Size:* nothing to download — this desk's shelves hold a library's own material, filed locally.{% else %}*Size:* {{ desk.sources }} sources — {{ desk.documents_display }} documents, {{ desk.passages_display }} passages{% if desk.entries > 0 %}, {{ desk.entries_display }} dictionary entries{% endif %}{% if desk.canonical_display %}; {{ desk.canonical_display }} on disk{% endif %}{% if desk.sync_display %}; a full sync measured at {{ desk.sync_display }}{% endif %} ({{ site.data.sources.as_of }}).{% endif %}

[Open the slavic desk]({{ '/axis/slavic/' | relative_url }})

### germanic

> The Germanicist — Gothic and Old English to the Norse sagas and the runestones, the word-hoard of all three branches.

All three branches, oldest layer to the print era. Gothic: the Wulfila Bible lemmatized, beside the proiel/ud treebanks. English: Old English verse and prose parsed (ASPR, YCOE, YCOEP, ISWOC) with Bosworth-Toller and Beowulf in Klaeber's edition (perseus-anglit); Middle English (CME, PCMEP, the MED headword list); early modern English at scale (EEBO-TCP, ECCO-TCP, Evans-TCP, PCEEC2's letters, EMMO's manuscripts, LEME's lexicons, the Stationers' Register, the Statutes of the Realm, British Library and Wellcome books). Continental West Germanic: Old High German and Old Saxon (ReA, the Heliand in HeliPaD), Middle High German (ReM), Early New High German (ReF, IPCHG), Middle Low German and Low Rhenish (ReN), the German print era (DTA, the Wolfenbüttel editions, the Deutsche Inschriften), Old Dutch, Early Middle Dutch and Old Frisian (the INT corpora), Dutch literature and newspapers (DBNL, Delpher), historical Yiddish (PPCHY). North Germanic: Old Icelandic sagas and manuscripts (IcePaHC, the Saga Corpus, Menota, the OICEN transcriptions) with Cleasby-Vigfusson and Zoëga, Faroese (FarPaHC), Old Norwegian and the Poetic Edda (Menotec), Old and early modern Swedish (Fornsvenska, Söderwall and Schlyter, Språkbanken's early modern Swedish corpora, the SDHK charters), Danish and Norwegian literature (ADL, Kierkegaard, Ibsen, MeMo, the Norwegian National Library), and the runic inscriptions (Rundata, RuneS, dual-tagged epigraphy). The Wiktionary historical-language shelves (Gothic, Old Norse, Old Swedish, Old Frisian, Middle Dutch, Middle English, Middle High German, Scots) round it out.

{% assign desk = site.data.sources.desks["germanic"] -%}
{% if desk.sources == 0 %}*Size:* nothing to download — this desk's shelves hold a library's own material, filed locally.{% else %}*Size:* {{ desk.sources }} sources — {{ desk.documents_display }} documents, {{ desk.passages_display }} passages{% if desk.entries > 0 %}, {{ desk.entries_display }} dictionary entries{% endif %}{% if desk.canonical_display %}; {{ desk.canonical_display }} on disk{% endif %}{% if desk.sync_display %}; a full sync measured at {{ desk.sync_display }}{% endif %} ({{ site.data.sources.as_of }}).{% endif %}

[Open the germanic desk]({{ '/axis/germanic/' | relative_url }})

### celtic

> The Celticist — from Lepontic stones to the Old Irish glossators.

Continental Celtic epigraphy (RIIG, Lexicon Leponticum and its word shelf), ogham Primitive Irish, CorPH's Early Irish, the St Gall Priscian glosses in Latin and Old Irish, the UD Old Irish treebanks, the kaikki attested-Celtic extracts riding wiktionary-recon, and the GPC open subset as the Welsh dictionary shelf.

{% assign desk = site.data.sources.desks["celtic"] -%}
{% if desk.sources == 0 %}*Size:* nothing to download — this desk's shelves hold a library's own material, filed locally.{% else %}*Size:* {{ desk.sources }} sources — {{ desk.documents_display }} documents, {{ desk.passages_display }} passages{% if desk.entries > 0 %}, {{ desk.entries_display }} dictionary entries{% endif %}{% if desk.canonical_display %}; {{ desk.canonical_display }} on disk{% endif %}{% if desk.sync_display %}; a full sync measured at {{ desk.sync_display }}{% endif %} ({{ site.data.sources.as_of }}).{% endif %}

[Open the celtic desk]({{ '/axis/celtic/' | relative_url }})

### italic

> The Italicist — the languages of pre-Roman Italy, Oscan to Etruscan to Raetic.

The Sabellic, Etruscan, Venetic and Raetic epigraphic shelves (CEIPoM, ItAnt, the Etruscan editions, TIR), Lepontic at the Celtic border, I.Sicily's island mix, and the Sabellic-to-Latin loan lane.

{% assign desk = site.data.sources.desks["italic"] -%}
{% if desk.sources == 0 %}*Size:* nothing to download — this desk's shelves hold a library's own material, filed locally.{% else %}*Size:* {{ desk.sources }} sources — {{ desk.documents_display }} documents, {{ desk.passages_display }} passages{% if desk.entries > 0 %}, {{ desk.entries_display }} dictionary entries{% endif %}{% if desk.canonical_display %}; {{ desk.canonical_display }} on disk{% endif %}{% if desk.sync_display %}; a full sync measured at {{ desk.sync_display }}{% endif %} ({{ site.data.sources.as_of }}).{% endif %}

[Open the italic desk]({{ '/axis/italic/' | relative_url }})

### etym

> The Comparative Indo-Europeanist — laryngeals, reflex chains, the long descent of words.

The reconstruction shelves: the kaikki proto-extracts, IE-CoR cognacy, LIV, the Leiden Latin dictionary, StarLing's bases, and the curated loan edges. Non-IE lanes of the same shelves ride their own axes too — dual-tagging, never folding.

{% assign desk = site.data.sources.desks["etym"] -%}
{% if desk.sources == 0 %}*Size:* nothing to download — this desk's shelves hold a library's own material, filed locally.{% else %}*Size:* {{ desk.sources }} sources — {{ desk.documents_display }} documents, {{ desk.passages_display }} passages{% if desk.entries > 0 %}, {{ desk.entries_display }} dictionary entries{% endif %}{% if desk.canonical_display %}; {{ desk.canonical_display }} on disk{% endif %}{% if desk.sync_display %}; a full sync measured at {{ desk.sync_display }}{% endif %} ({{ site.data.sources.as_of }}).{% endif %}

[Open the etym desk]({{ '/axis/etym/' | relative_url }})

### biblical

> The Biblical scholar — one text across Hebrew, Greek, Latin, Syriac, Coptic and English witnesses.

The cross-language scripture hat: the Masoretic shelves and the Scrolls, the Greek NT, Vulgate and WEB, Peshitta and the Syriac corpus, Coptic Scriptorium, the Targums, and the OSHB-BHSA bridging module. The hebrew and syriac language desks coexist with this hat by design.

{% assign desk = site.data.sources.desks["biblical"] -%}
{% if desk.sources == 0 %}*Size:* nothing to download — this desk's shelves hold a library's own material, filed locally.{% else %}*Size:* {{ desk.sources }} sources — {{ desk.documents_display }} documents, {{ desk.passages_display }} passages{% if desk.entries > 0 %}, {{ desk.entries_display }} dictionary entries{% endif %}{% if desk.canonical_display %}; {{ desk.canonical_display }} on disk{% endif %}{% if desk.sync_display %}; a full sync measured at {{ desk.sync_display }}{% endif %} ({{ site.data.sources.as_of }}).{% endif %}

[Open the biblical desk]({{ '/axis/biblical/' | relative_url }})

### hebrew

> The Hebraist — Masoretic vowels, Qumran consonants, the Aramaic of the Targums.

The Hebrew-and-Aramaic language desk beside the cross-language biblical hat: OSHB, BHSA, DSS, SDBH and the lexicon shelf, the Sefaria Targums, the bridging crosswalk, and IIP's inscriptions of Israel/Palestine.

{% assign desk = site.data.sources.desks["hebrew"] -%}
{% if desk.sources == 0 %}*Size:* nothing to download — this desk's shelves hold a library's own material, filed locally.{% else %}*Size:* {{ desk.sources }} sources — {{ desk.documents_display }} documents, {{ desk.passages_display }} passages{% if desk.entries > 0 %}, {{ desk.entries_display }} dictionary entries{% endif %}{% if desk.canonical_display %}; {{ desk.canonical_display }} on disk{% endif %}{% if desk.sync_display %}; a full sync measured at {{ desk.sync_display }}{% endif %} ({{ site.data.sources.as_of }}).{% endif %}

[Open the hebrew desk]({{ '/axis/hebrew/' | relative_url }})

### syriac

> The Syriacist — the Peshitta and the estrangela bookshelf.

The Syriac language desk: the ETCBC Peshitta and the Digital Syriac Corpus, riding beside the biblical hat by design.

{% assign desk = site.data.sources.desks["syriac"] -%}
{% if desk.sources == 0 %}*Size:* nothing to download — this desk's shelves hold a library's own material, filed locally.{% else %}*Size:* {{ desk.sources }} sources — {{ desk.documents_display }} documents, {{ desk.passages_display }} passages{% if desk.entries > 0 %}, {{ desk.entries_display }} dictionary entries{% endif %}{% if desk.canonical_display %}; {{ desk.canonical_display }} on disk{% endif %}{% if desk.sync_display %}; a full sync measured at {{ desk.sync_display }}{% endif %} ({{ site.data.sources.as_of }}).{% endif %}

[Open the syriac desk]({{ '/axis/syriac/' | relative_url }})

### ethiopic

> The Ethiopicist — Aksum to the scriptoria: Enoch, Jubilees, and the Geʿez Bible.

The Ethiopic (Gǝʿǝz) desk in the Oriental-Christian neighborhood: the Beta maṣāḥǝft transcriptions (the Geʿez Bible, 1 Enoch, Jubilees, the Kebra nagast, royal chronicles), Dillmann's Lexicon, and the TraCES analyzed corpus with its Aksumite inscriptions — riding beside the biblical hat by design.

{% assign desk = site.data.sources.desks["ethiopic"] -%}
{% if desk.sources == 0 %}*Size:* nothing to download — this desk's shelves hold a library's own material, filed locally.{% else %}*Size:* {{ desk.sources }} sources — {{ desk.documents_display }} documents, {{ desk.passages_display }} passages{% if desk.entries > 0 %}, {{ desk.entries_display }} dictionary entries{% endif %}{% if desk.canonical_display %}; {{ desk.canonical_display }} on disk{% endif %}{% if desk.sync_display %}; a full sync measured at {{ desk.sync_display }}{% endif %} ({{ site.data.sources.as_of }}).{% endif %}

[Open the ethiopic desk]({{ '/axis/ethiopic/' | relative_url }})

### arabic

> The Arabist — the Islamicate library whole, Quran and hadith to falsafa and adab.

The OpenITI lane: premodern Arabic and Persian literature at corpus scale — Quran and hadith, history and biography, law and falsafa, the dīwāns and adab — with the Persian shelf (Ḥāfiẓ, Ibn Sīnā) riding the same Arabic-script fold that makes ara/fas cross-searchable — and DiCCAS, disaster accounts excerpted from ten classical sources with catastrophe terminology tagged — and the KITAB text-reuse instrument: upstream-computed reuse edges joining the held OpenITI books pairwise on the intertext desk.

{% assign desk = site.data.sources.desks["arabic"] -%}
{% if desk.sources == 0 %}*Size:* nothing to download — this desk's shelves hold a library's own material, filed locally.{% else %}*Size:* {{ desk.sources }} sources — {{ desk.documents_display }} documents, {{ desk.passages_display }} passages{% if desk.entries > 0 %}, {{ desk.entries_display }} dictionary entries{% endif %}{% if desk.canonical_display %}; {{ desk.canonical_display }} on disk{% endif %}{% if desk.sync_display %}; a full sync measured at {{ desk.sync_display }}{% endif %} ({{ site.data.sources.as_of }}).{% endif %}

[Open the arabic desk]({{ '/axis/arabic/' | relative_url }})

### hittite

> The Hittitologist — Anatolia in cuneiform, KBo and KUB by tablet and line.

The Hittite desk: TLHdig's tablet corpus (dual-tagged cuneiform by ruling — its lines also carry Akkadian, Sumerian, Luwian, Hattic, Hurrian), the glossed Hittite texts, the UD Hittite treebank, and ACLT's Hieroglyphic Luwian inscriptions.

{% assign desk = site.data.sources.desks["hittite"] -%}
{% if desk.sources == 0 %}*Size:* nothing to download — this desk's shelves hold a library's own material, filed locally.{% else %}*Size:* {{ desk.sources }} sources — {{ desk.documents_display }} documents, {{ desk.passages_display }} passages{% if desk.entries > 0 %}, {{ desk.entries_display }} dictionary entries{% endif %}{% if desk.canonical_display %}; {{ desk.canonical_display }} on disk{% endif %}{% if desk.sync_display %}; a full sync measured at {{ desk.sync_display }}{% endif %} ({{ site.data.sources.as_of }}).{% endif %}

[Open the hittite desk]({{ '/axis/hittite/' | relative_url }})

### cuneiform

> The Assyriologist — Sumerian, Akkadian, Ugaritic, Hittite: the tablet world entire.

The cuneiform-culture shelves: Oracc and CDLI, ETCSL's Sumerian literature, eBL's fragments, the Copenhagen Ugaritic Corpus (alphabetic cuneiform), and TLHdig shared with the Hittitologist.

{% assign desk = site.data.sources.desks["cuneiform"] -%}
{% if desk.sources == 0 %}*Size:* nothing to download — this desk's shelves hold a library's own material, filed locally.{% else %}*Size:* {{ desk.sources }} sources — {{ desk.documents_display }} documents, {{ desk.passages_display }} passages{% if desk.entries > 0 %}, {{ desk.entries_display }} dictionary entries{% endif %}{% if desk.canonical_display %}; {{ desk.canonical_display }} on disk{% endif %}{% if desk.sync_display %}; a full sync measured at {{ desk.sync_display }}{% endif %} ({{ site.data.sources.as_of }}).{% endif %}

[Open the cuneiform desk]({{ '/axis/cuneiform/' | relative_url }})

### egyptian

> The Egyptologist — hieroglyphs to Coptic, one language across four millennia of script.

The Egyptian-Coptic continuum: the TLA corpora and word list (tla-hf, aes, aed), the Coptic lexicon with its egy-cop crosswalk, and Coptic Scriptorium.

{% assign desk = site.data.sources.desks["egyptian"] -%}
{% if desk.sources == 0 %}*Size:* nothing to download — this desk's shelves hold a library's own material, filed locally.{% else %}*Size:* {{ desk.sources }} sources — {{ desk.documents_display }} documents, {{ desk.passages_display }} passages{% if desk.entries > 0 %}, {{ desk.entries_display }} dictionary entries{% endif %}{% if desk.canonical_display %}; {{ desk.canonical_display }} on disk{% endif %}{% if desk.sync_display %}; a full sync measured at {{ desk.sync_display }}{% endif %} ({{ site.data.sources.as_of }}).{% endif %}

[Open the egyptian desk]({{ '/axis/egyptian/' | relative_url }})

### iranian

> The Iranologist — the Avesta to the Achaemenid inscriptions, Old Iranian liturgy toward Middle Persian.

The Iranian-language lane, Zoroastrian canon at its heart: the TITUS Avesta (Old Iranian liturgy — grant-gated private research, not a public holding) and the Old Persian of the Achaemenid royal inscriptions, which ride the ORACC and CDLI cuneiform shelves whole — their trilinguals' Old Persian column the desk's shared lane with the tablet world — classical Persian literature (Hafez's Divan with its aligned English, perseus-farsilit) — and the Middle Iranian east: Skjærvø's British Library Khotanese editions, the Invisible East catalog's Khotanese/Sogdian/Bactrian/Judeo-Persian documents, and the trilingual ŠKZ inscription with its Parthian and Middle Persian columns.

{% assign desk = site.data.sources.desks["iranian"] -%}
{% if desk.sources == 0 %}*Size:* nothing to download — this desk's shelves hold a library's own material, filed locally.{% else %}*Size:* {{ desk.sources }} sources — {{ desk.documents_display }} documents, {{ desk.passages_display }} passages{% if desk.entries > 0 %}, {{ desk.entries_display }} dictionary entries{% endif %}{% if desk.canonical_display %}; {{ desk.canonical_display }} on disk{% endif %}{% if desk.sync_display %}; a full sync measured at {{ desk.sync_display }}{% endif %} ({{ site.data.sources.as_of }}).{% endif %}

[Open the iranian desk]({{ '/axis/iranian/' | relative_url }})

### indic

> The Indologist — Veda to sastra, the Sanskrit library and its instruments.

The Sanskrit, Prakrit and Pali lane: GRETIL and SARIT, the DCS treebank, Monier-Williams, the Vedic UD treebank, and SuttaCentral's canon.

{% assign desk = site.data.sources.desks["indic"] -%}
{% if desk.sources == 0 %}*Size:* nothing to download — this desk's shelves hold a library's own material, filed locally.{% else %}*Size:* {{ desk.sources }} sources — {{ desk.documents_display }} documents, {{ desk.passages_display }} passages{% if desk.entries > 0 %}, {{ desk.entries_display }} dictionary entries{% endif %}{% if desk.canonical_display %}; {{ desk.canonical_display }} on disk{% endif %}{% if desk.sync_display %}; a full sync measured at {{ desk.sync_display }}{% endif %} ({{ site.data.sources.as_of }}).{% endif %}

[Open the indic desk]({{ '/axis/indic/' | relative_url }})

### buddhist

> The Buddhologist — the dharma across the Pali, Sanskrit, Chinese and Tibetan canons.

Cross-cutting by design: SuttaCentral, CBETA, SARIT, and GRETIL whole — membership is whole-source, so GRETIL rides here although only part of its shelf is Buddhist — and the Derge Kangyur and Tengyur: the fourth canon leg.

{% assign desk = site.data.sources.desks["buddhist"] -%}
{% if desk.sources == 0 %}*Size:* nothing to download — this desk's shelves hold a library's own material, filed locally.{% else %}*Size:* {{ desk.sources }} sources — {{ desk.documents_display }} documents, {{ desk.passages_display }} passages{% if desk.entries > 0 %}, {{ desk.entries_display }} dictionary entries{% endif %}{% if desk.canonical_display %}; {{ desk.canonical_display }} on disk{% endif %}{% if desk.sync_display %}; a full sync measured at {{ desk.sync_display }}{% endif %} ({{ site.data.sources.as_of }}).{% endif %}

[Open the buddhist desk]({{ '/axis/buddhist/' | relative_url }})

### tibetan

> The Tibetologist — the Land of Snows from Dunhuang documents to the complete Derge canon.

The Tibetan desk opens with the canon whole: the Public-Domain Digital Derge Kangyur and Tengyur (Esukhia's exact-representation of the woodblocks, Toh numbers as the crosswalk key), 84000's English translation layer, OTDO's Old Tibetan documents, and the gold-annotation lane (SOAS POS, the Annals and Chronicle); the lexicon shelves join as their packets land.

{% assign desk = site.data.sources.desks["tibetan"] -%}
{% if desk.sources == 0 %}*Size:* nothing to download — this desk's shelves hold a library's own material, filed locally.{% else %}*Size:* {{ desk.sources }} sources — {{ desk.documents_display }} documents, {{ desk.passages_display }} passages{% if desk.entries > 0 %}, {{ desk.entries_display }} dictionary entries{% endif %}{% if desk.canonical_display %}; {{ desk.canonical_display }} on disk{% endif %}{% if desk.sync_display %}; a full sync measured at {{ desk.sync_display }}{% endif %} ({{ site.data.sources.as_of }}).{% endif %}

[Open the tibetan desk]({{ '/axis/tibetan/' | relative_url }})

### korean

> The Koreanist — the hanmun state record and the first hangul vernacular.

The Korean desk opens on the dynastic record itself: the Veritable Records of Joseon (sillok) in the original hanmun via NIKH's open XML dumps, joined by the Goryeosa family on the same DTD (the pre-Joseon dynastic history, its chronological digest, and the state council's daily register), with the Seungjeongwon ilgi and the ITKC classics to follow, and the Middle Korean Wikisource shelf as the vernacular leg. The OKHC historical slice widens the desk beyond the state record: the Samguk sagi (the oldest Korean history), the Ilseongnok, the ITKC munjip mass, and the AKS/Kyujanggak/NHM old-literature shelves, each record carrying its own PD-vs-nc label.

{% assign desk = site.data.sources.desks["korean"] -%}
{% if desk.sources == 0 %}*Size:* nothing to download — this desk's shelves hold a library's own material, filed locally.{% else %}*Size:* {{ desk.sources }} sources — {{ desk.documents_display }} documents, {{ desk.passages_display }} passages{% if desk.entries > 0 %}, {{ desk.entries_display }} dictionary entries{% endif %}{% if desk.canonical_display %}; {{ desk.canonical_display }} on disk{% endif %}{% if desk.sync_display %}; a full sync measured at {{ desk.sync_display }}{% endif %} ({{ site.data.sources.as_of }}).{% endif %}

[Open the korean desk]({{ '/axis/korean/' | relative_url }})

### sea

> The Southeast Asianist — the Indic cosmopolis at its eastern edge: Sanskrit charters beside the vernaculars they seeded.

Epigraphy-first, opening on the DHARMA corpora: the Old Khmer inscriptions (the Cœdès K-numbers), the Campā corpus, the Nusantara charters (Old Malay, Old Javanese, Old Sundanese), the Pyu corpus, and the Bagan Old Burmese inscriptions — with the kakawin critical editions as the literary wing and the Old Javanese Wordnet as its glossary, joining as their packets land.

{% assign desk = site.data.sources.desks["sea"] -%}
{% if desk.sources == 0 %}*Size:* nothing to download — this desk's shelves hold a library's own material, filed locally.{% else %}*Size:* {{ desk.sources }} sources — {{ desk.documents_display }} documents, {{ desk.passages_display }} passages{% if desk.entries > 0 %}, {{ desk.entries_display }} dictionary entries{% endif %}{% if desk.canonical_display %}; {{ desk.canonical_display }} on disk{% endif %}{% if desk.sync_display %}; a full sync measured at {{ desk.sync_display }}{% endif %} ({{ site.data.sources.as_of }}).{% endif %}

[Open the sea desk]({{ '/axis/sea/' | relative_url }})

### sinitic

> The Sinologist — the classical Chinese written world and its phonological deep past.

Literary and classical Chinese with its reconstruction instruments: Kanripo and CBETA, TLS, Baxter-Sagart and the Qieyun-system database, Unihan, the Heian hanzi dictionaries, the UD lzh treebanks, SuttaCentral's Agamas, the kaikki zh extract riding wiktionary-recon — the Đại Việt classical shelf (the sinographic cosmopolis reaching Vietnam, as sillok reaches Korea) — and the desk's instruments: the CHGIS historical gazetteer (TGAZ placenames, 221 BCE–1911) and the CBDB prosopography artifact (~658k persons, held for the persons-layer ruling).

{% assign desk = site.data.sources.desks["sinitic"] -%}
{% if desk.sources == 0 %}*Size:* nothing to download — this desk's shelves hold a library's own material, filed locally.{% else %}*Size:* {{ desk.sources }} sources — {{ desk.documents_display }} documents, {{ desk.passages_display }} passages{% if desk.entries > 0 %}, {{ desk.entries_display }} dictionary entries{% endif %}{% if desk.canonical_display %}; {{ desk.canonical_display }} on disk{% endif %}{% if desk.sync_display %}; a full sync measured at {{ desk.sync_display }}{% endif %} ({{ site.data.sources.as_of }}).{% endif %}

[Open the sinitic desk]({{ '/axis/sinitic/' | relative_url }})

### japonic

> The Japanologist — Old Japanese song to the Sino-Japanese dictionary tradition.

The Japanese lane, premodern-first: Genji in Ikeda's critical edition at manuscript-line grain, the Kokinshū and two Man'yōshū witnesses in NIJL's TEI, the みんなで翻刻 crowd-transcription mass, and the NRCT historical gazetteer — beside the ONCOJ corpus and lexicon, EDRDG's dictionaries, HDIC and Unihan shared with the Sinologist, and the kaikki ojp extract riding wiktionary-recon.

{% assign desk = site.data.sources.desks["japonic"] -%}
{% if desk.sources == 0 %}*Size:* nothing to download — this desk's shelves hold a library's own material, filed locally.{% else %}*Size:* {{ desk.sources }} sources — {{ desk.documents_display }} documents, {{ desk.passages_display }} passages{% if desk.entries > 0 %}, {{ desk.entries_display }} dictionary entries{% endif %}{% if desk.canonical_display %}; {{ desk.canonical_display }} on disk{% endif %}{% if desk.sync_display %}; a full sync measured at {{ desk.sync_display }}{% endif %} ({{ site.data.sources.as_of }}).{% endif %}

[Open the japonic desk]({{ '/axis/japonic/' | relative_url }})

### turkic

> The Turkologist — the runiform steppe to the Chagatai chancery, one literary continuum.

The Turkic historical lane, opening on ATMO's Jarring-collection Turki manuscripts (line-by-line TEI, Perso-Arabic with transliteration) and the kaikki Old Turkic / Old Uyghur / Chagatai extracts — the Wilkens Old Uyghur dictionary and the runiform inscriptions joining as their packets and asks land.

{% assign desk = site.data.sources.desks["turkic"] -%}
{% if desk.sources == 0 %}*Size:* nothing to download — this desk's shelves hold a library's own material, filed locally.{% else %}*Size:* {{ desk.sources }} sources — {{ desk.documents_display }} documents, {{ desk.passages_display }} passages{% if desk.entries > 0 %}, {{ desk.entries_display }} dictionary entries{% endif %}{% if desk.canonical_display %}; {{ desk.canonical_display }} on disk{% endif %}{% if desk.sync_display %}; a full sync measured at {{ desk.sync_display }}{% endif %} ({{ site.data.sources.as_of }}).{% endif %}

[Open the turkic desk]({{ '/axis/turkic/' | relative_url }})

### mongolic

> The Mongolist — the Secret History's empire in its own words, hanzi transcription beside romanization.

The Mongolic-Tungusic lane, opening on Street's romanized Secret History via Monumenta Altaica (use granted by the site's maintainer, 2026-09-27) — the kaikki Manchu extract, the zh.wikisource hanzi transmission text and the Manchu corpus asks joining as they land.

{% assign desk = site.data.sources.desks["mongolic"] -%}
{% if desk.sources == 0 %}*Size:* nothing to download — this desk's shelves hold a library's own material, filed locally.{% else %}*Size:* {{ desk.sources }} sources — {{ desk.documents_display }} documents, {{ desk.passages_display }} passages{% if desk.entries > 0 %}, {{ desk.entries_display }} dictionary entries{% endif %}{% if desk.canonical_display %}; {{ desk.canonical_display }} on disk{% endif %}{% if desk.sync_display %}; a full sync measured at {{ desk.sync_display }}{% endif %} ({{ site.data.sources.as_of }}).{% endif %}

[Open the mongolic desk]({{ '/axis/mongolic/' | relative_url }})

### americas

> The Americanist — the colonial record of the indigenous Americas, Zapotec testaments to the Andean chronicle.

The indigenous-Americas lane, colonial-era first: Ticha's Valley Zapotec TEI (Córdova's 1578 Arte, Agüero's 1666 Miscelaneo, the testaments and their period Spanish translations), the Royal Danish Library's Guaman Poma Nueva corónica (Spanish with Quechua and Aymara passages), and the UD Tupinambá and Old Guaraní treebanks of the Jesuit grammars and catechisms — the modern UD treebanks of American languages deliberately out.

{% assign desk = site.data.sources.desks["americas"] -%}
{% if desk.sources == 0 %}*Size:* nothing to download — this desk's shelves hold a library's own material, filed locally.{% else %}*Size:* {{ desk.sources }} sources — {{ desk.documents_display }} documents, {{ desk.passages_display }} passages{% if desk.entries > 0 %}, {{ desk.entries_display }} dictionary entries{% endif %}{% if desk.canonical_display %}; {{ desk.canonical_display }} on disk{% endif %}{% if desk.sync_display %}; a full sync measured at {{ desk.sync_display }}{% endif %} ({{ site.data.sources.as_of }}).{% endif %}

[Open the americas desk]({{ '/axis/americas/' | relative_url }})

### africa

> The Africanist — Ajami manuscripts beyond the Nile–Ethiopia axis, Hausa praise poems to Wolof Murid verse.

Africa beyond the Egyptian and Ethiopic desks: the NEH Ajami collection's Hausa, Mandinka, Fula and Wolof manuscripts in romanized transcription, the public-domain reference shelf in archive.org's uncorrected OCR — Griffith's Old Nubian texts, the Swahili of Steere, Taylor, Büttner and Velten, Schön's and Robinson's Hausa, Hanoteau's Tuareg grammar and Kabyle poetry, Koelle's Vai — and the Old Nubian UD treebank, the medieval Nile kingdoms' language parsed word by word.

{% assign desk = site.data.sources.desks["africa"] -%}
{% if desk.sources == 0 %}*Size:* nothing to download — this desk's shelves hold a library's own material, filed locally.{% else %}*Size:* {{ desk.sources }} sources — {{ desk.documents_display }} documents, {{ desk.passages_display }} passages{% if desk.entries > 0 %}, {{ desk.entries_display }} dictionary entries{% endif %}{% if desk.canonical_display %}; {{ desk.canonical_display }} on disk{% endif %}{% if desk.sync_display %}; a full sync measured at {{ desk.sync_display }}{% endif %} ({{ site.data.sources.as_of }}).{% endif %}

[Open the africa desk]({{ '/axis/africa/' | relative_url }})

### baltic

> The Balticist — the Lutheran-print littoral, Mancelius' Latvian to Agricola's Finnish.

The early vernaculars of the eastern Baltic shore, where the Reformation and the Counter-Reformation first put Baltic and Finnic languages into print: SENIE's Old Latvian (1507–1800 — the catechisms, Mancelius, Glück's Bible, the manuscript dictionaries), with the Old Literary Finnish and the Old Lithuanian, Old Prussian and Old Estonian shelves joining as their packets land.

{% assign desk = site.data.sources.desks["baltic"] -%}
{% if desk.sources == 0 %}*Size:* nothing to download — this desk's shelves hold a library's own material, filed locally.{% else %}*Size:* {{ desk.sources }} sources — {{ desk.documents_display }} documents, {{ desk.passages_display }} passages{% if desk.entries > 0 %}, {{ desk.entries_display }} dictionary entries{% endif %}{% if desk.canonical_display %}; {{ desk.canonical_display }} on disk{% endif %}{% if desk.sync_display %}; a full sync measured at {{ desk.sync_display }}{% endif %} ({{ site.data.sources.as_of }}).{% endif %}

[Open the baltic desk]({{ '/axis/baltic/' | relative_url }})

### uralic

> The Uralicist — the Old Hungarian codices and Agricola's Finnish to the Samoyed field notebooks, one family across nine branches.

The Uralic family whole, Finnic and Saami to Hungarian, Mordvin, Permic, Ob-Ugric and Samoyedic. It holds the Old Hungarian codices (the Old Hungarian Concordance and the Ómagyar Korpusz), Old Literary Finnish (VKS, 1543–1810; Agricola's works; the Finnish of 1810–1880), VAKK's Old Written Estonian and the Estonian books of DIGAR in uncorrected OCR; the Finnic folk poetry (SKVR's Finnish and Karelian runosongs, ERAB's Estonian runosongs); Livonian and the GiellaLT corpora and dictionaries of the Saami, Finnic, Permic, Mari and Mordvin languages; Paasonen's Mordvin texts, the Erzya folk poetry and the Erzya New Testament of 1821; the Budapest old fieldwork texts in Udmurt, Khanty and Nenets; the INEL corpora of Kamas, Enets, Nganasan, Nenets and Selkup; the Uralic Universal Dependencies treebanks and Wiktionary shelves; and the comparative layer (UraLex's basic-vocabulary cognate sets; the Proto-Uralic, Proto-Finnic and Proto-Saami Wiktionary shelves; the West Old Turkic loans into Hungarian). Where a language has little written history, modern fieldwork documentation is in scope, its recording period stated.

{% assign desk = site.data.sources.desks["uralic"] -%}
{% if desk.sources == 0 %}*Size:* nothing to download — this desk's shelves hold a library's own material, filed locally.{% else %}*Size:* {{ desk.sources }} sources — {{ desk.documents_display }} documents, {{ desk.passages_display }} passages{% if desk.entries > 0 %}, {{ desk.entries_display }} dictionary entries{% endif %}{% if desk.canonical_display %}; {{ desk.canonical_display }} on disk{% endif %}{% if desk.sync_display %}; a full sync measured at {{ desk.sync_display }}{% endif %} ({{ site.data.sources.as_of }}).{% endif %}

[Open the uralic desk]({{ '/axis/uralic/' | relative_url }})

### pacific

> The Pacific philologist — the Polynesian languages in their first prints, the Māori press to the mission Bibles.

The languages of the Pacific in their own historical texts, opening on the Niupepa collection: the Māori-language newspapers of 1842–1932 at the page grain, with the island print shelves joining as their packets land.

{% assign desk = site.data.sources.desks["pacific"] -%}
{% if desk.sources == 0 %}*Size:* nothing to download — this desk's shelves hold a library's own material, filed locally.{% else %}*Size:* {{ desk.sources }} sources — {{ desk.documents_display }} documents, {{ desk.passages_display }} passages{% if desk.entries > 0 %}, {{ desk.entries_display }} dictionary entries{% endif %}{% if desk.canonical_display %}; {{ desk.canonical_display }} on disk{% endif %}{% if desk.sync_display %}; a full sync measured at {{ desk.sync_display }}{% endif %} ({{ site.data.sources.as_of }}).{% endif %}

[Open the pacific desk]({{ '/axis/pacific/' | relative_url }})

### local

> The Librarian — the owner's own shelves: dossiers, library, notes, and the sources' own records.

The canonical-memory shelves (architecture §16): local-language, local-lemmas, local-library, local-notes, local-source.

{% assign desk = site.data.sources.desks["local"] -%}
{% if desk.sources == 0 %}*Size:* nothing to download — this desk's shelves hold a library's own material, filed locally.{% else %}*Size:* {{ desk.sources }} sources — {{ desk.documents_display }} documents, {{ desk.passages_display }} passages{% if desk.entries > 0 %}, {{ desk.entries_display }} dictionary entries{% endif %}{% if desk.canonical_display %}; {{ desk.canonical_display }} on disk{% endif %}{% if desk.sync_display %}; a full sync measured at {{ desk.sync_display }}{% endif %} ({{ site.data.sources.as_of }}).{% endif %}

[Open the local desk]({{ '/axis/local/' | relative_url }})

---

The desk listing on this page is a projection of the live registry
(`config/axes.yml`), regenerated with `rake site:axes` and pinned to the
registry by the suite — it can never silently drift from the sources it
documents.
