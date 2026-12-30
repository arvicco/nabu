---
title: The Library
permalink: /library/
description: >-
  The collections of the Nabu library: classical Greek and Latin, papyri,
  Sanskrit and the Indic canons, cuneiform, Arabic and Persian, the Chinese
  and Tibetan canons, Korean, Japanese, Southeast Asian epigraphy,
  Egyptian, Hebrew, Ethiopic, the Middle Iranian and Turkic east, Romance,
  Germanic, English, Slavic, Celtic, and the colonial Americas — with the
  reference shelf of dictionaries.
---

{% assign census = site.data.census -%}
Live counts as of **{{ census.as_of }}**: **{{ census.documents_display }} documents /
{{ census.passages_display }} passages** across {{ census.live_sources }} registered, synced
sources (the full registry counts {{ census.registry_rows }} rows: {{ census.corpus_sources }}
corpus sources, {{ census.local_shelves }} local shelves, and {{ census.feature_modules }}
feature modules), plus **{{ census.dictionary_entries_display }} dictionary entries** on the
reference shelf and **{{ census.gold_lemmas_m }} million [gold]({{ '/glossary/' | relative_url }}#gold-and-silver) [lemma]({{ '/glossary/' | relative_url }}#lemma) annotations in
{{ census.gold_languages }} languages** (a further {{ census.silver_lemmas_display }} lemma
rows in {{ census.silver_languages }} languages ride an honestly labelled silver tier —
machine-suggested or upstream-undisambiguated, excluded from gold-only search).
{%- assign t0 = census.top_languages[0] %}
{%- assign t1 = census.top_languages[1] %}
{%- assign t2 = census.top_languages[2] %}
{%- assign t3 = census.top_languages[3] %}
{%- assign t4 = census.top_languages[4] %}
{%- assign t5 = census.top_languages[5] %}
{%- assign n0 = site.data.language_notes[t0.code] | split: " — " | first %}
{%- assign n1 = site.data.language_notes[t1.code] | split: " — " | first %}
{%- assign n2 = site.data.language_notes[t2.code] | split: " — " | first %}
{%- assign n3 = site.data.language_notes[t3.code] | split: " — " | first %}
{%- assign n4 = site.data.language_notes[t4.code] | split: " — " | first %}
{%- assign n5 = site.data.language_notes[t5.code] | split: " — " | first %}
{{ n0 }} is the largest language in the catalog at {{ t0.millions }} million
passages, ahead of {{ n1 }} ({{ t1.millions }} million) and {{ n2 }}
({{ t2.millions }} million), with {{ n3 }}, {{ n4 }} and {{ n5 }} next;
{{ census.language_codes }} language codes appear in all, each resolving
through the historical-stage ladders described on the
[Languages]({{ '/languages/' | relative_url }}) page.

The table lists every collection. Its sizes were read from the live catalog
on {{ site.data.sources.as_of }} and are regenerated at every refresh of
the site. Each collection name links to its short description below, and each
row is itself linkable by shelf name — `/library/#shelf-celtic`,
`/library/#shelf-korean`. The authoritative shelf map is
[docs/library.md](https://github.com/arvicco/nabu/blob/main/docs/library.md)
in the repository; the same shelves grouped by scholarly [desk]({{ '/glossary/' | relative_url }}#desk), each with its
instruments, CLI recipes and terminal setup, are the
[research desks]({{ '/axis/' | relative_url }}). The last column gives each
collection's [licence class]({{ '/glossary/' | relative_url }}#licence-class).

{% assign shelves = site.data.sources.shelves -%}
| Collection | Contents | Period | Size (documents / passages) | License class |
|---|---|---|---|---|
| <span id="shelf-classical-greek"></span>[Classical Greek](#classical-greek-literature) | Perseus: Homer, the tragedians, Herodotus, Plato, Galen, with aligned English translations | 8th c. BCE – 3rd c. CE | {{ shelves["classical-greek"].size_display }} | CC BY-SA |
| <span id="shelf-post-classical-greek"></span>[Post-classical Greek](#post-classical-greek) | First1KGreek: Athenaeus, Philo, church fathers, Swete's Septuagint | 3rd c. BCE – 6th c. CE | {{ shelves["post-classical-greek"].size_display }} | CC BY-SA |
| <span id="shelf-greek-silver"></span>[Greek silver layer](#the-greek-silver-layer) | Diorisis and GLAUx: machine-lemmatized second editions of the Greek canon, honestly labelled | Homer – early Byzantium | {{ shelves["greek-silver"].size_display }} | CC BY-SA / mixed per document |
| <span id="shelf-classical-latin"></span>[Classical Latin](#classical-latin-literature) | Perseus: Vergil, Ovid, Cicero, Livy, Tacitus, with aligned English translations | 3rd c. BCE – Late Antiquity | {{ shelves["classical-latin"].size_display }} | CC BY-SA |
| <span id="shelf-latin-romance"></span>[Latin–Romance continuum](#the-latinromance-continuum) | digilibLT late-antique Latin, openMGH, CroALa, Corpus Córporum's Patrologia; BFM Old French, the MCVF and PPCHF parsed Old and Middle French, FreEM's lemmatized early-modern French, the Galician-Portuguese cantigas, Old Spanish, Portuguese, Catalan, Occitan, Sardinian and Judeo-Spanish shelves; NOSCEMUS's early modern scientific Latin, the Socinian correspondence, the mazarinades of the Fronde | 2nd c. CE – early modern | {{ shelves["latin-romance"].size_display }} | CC BY / CC BY-SA / NC / written grant |
| <span id="shelf-liturgy-chant"></span>[Liturgy and chant](#liturgy-and-chant) | The service books and sung repertory of medieval Christendom: Divinum Officium's traditional Roman Breviary and Missal, GregoBase's Gregorian chant transcriptions, the Cantus Database's manuscript chant inventories, the Analecta Hymnica scans, the Greek Orthodox service books and Ponomar's Church Slavonic Hours | late antiquity – 20th c. | {{ shelves["liturgy-chant"].size_display }} | PD / CC0 / NC / GPL |
| <span id="shelf-papyri"></span>[Documentary papyri](#documentary-papyri) | Papyri.info DDbDP: contracts, letters, tax receipts (Greek, Coptic, Latin, Arabic, Demotic) | c. 300 BCE – 8th c. CE | {{ shelves["papyri"].size_display }} | CC BY |
| <span id="shelf-latin-inscriptions"></span>[Latin inscriptions](#latin-inscriptions) | Epigraphic Database Heidelberg: epitaphs, dedications, milestones from the whole empire, with genre facets | Republic – Late Antiquity | {{ shelves["latin-inscriptions"].size_display }} | CC BY-SA |
| <span id="shelf-greek-inscriptions"></span>[Greek inscriptions](#greek-inscriptions) | Attic Inscriptions Online: the inscriptions of Attica in English translation, with AIO's own Greek editions | Archaic – Roman | {{ shelves["greek-inscriptions"].size_display }} | CC BY-SA |
| <span id="shelf-armenian-inscriptions"></span>[Armenian inscriptions](#armenian-inscriptions) | ArmEpiC: the Artsakh inscriptions — donation records, building texts and khachkars of the monasteries of Khachen, lemmatized and translated | 12th – 20th c. CE | {{ shelves["armenian-inscriptions"].size_display }} | CC BY-NC |
| <span id="shelf-georgian-inscriptions"></span>[Georgian inscriptions](#georgian-inscriptions) | The Epigraphic Corpus of Georgia: the Aramaic of Armazi, late-antique Greek tombs, and the Georgian inscriptions of churches, crosses and fortresses, lemmatized and translated | Roman era – late Middle Ages | {{ shelves["georgian-inscriptions"].size_display }} | CC BY-NC-SA |
| <span id="shelf-classical-armenian"></span>[Classical Armenian](#classical-armenian) | The Bible in the Constantinople edition of 1895, every word with its dictionary form and gloss; the thirteen fifth-century authors of Matenagirk Hayots, from Koriun to Łazar Pʿarpecʿi | 5th c. CE; printed 1895 | {{ shelves["classical-armenian"].size_display }} | Non-commercial; CC BY |
| <span id="shelf-inscriptions-of-italy"></span>[Inscriptions of Italy](#latin-inscriptions) | Epigraphic Database Roma: the peninsula itself, the geographic complement of Heidelberg's provinces — dated and faceted end to end | Republic – Late Antiquity | {{ shelves["inscriptions-of-italy"].size_display }} | CC BY |
| <span id="shelf-celtic"></span>[Celtic](#celtic) | CorPH Early Irish (gold-lemmatized), the RIIG Gaulish inscriptions, the Ogham in 3D stones, the traditional literature of Cornwall in Old, Middle and Late Cornish | c. 2nd c. BCE – 10th c. CE | {{ shelves["celtic"].size_display }} | CC BY / CC BY-SA / MIT (ogham held at the stricter `nc` of its two statements) |
| <span id="shelf-coptic"></span>[Coptic](#coptic) | Coptic Scriptorium: the complete Sahidic and Bohairic New Testaments, monastic and patristic prose, gold-lemmatized | c. 3rd – 10th c. CE | {{ shelves["coptic"].size_display }} | CC BY per document (source class `nc`) |
| <span id="shelf-sanskrit"></span>[Sanskrit](#sanskrit) | GRETIL: Rāmāyaṇa, purāṇas, kāvya, śāstra, the Ṛgveda with Vedic accents | c. 1200 BCE – 18th c. CE | {{ shelves["sanskrit"].size_display }} | CC BY-NC-SA |
| <span id="shelf-indic-expansion"></span>[Indic expansion](#the-indic-expansion) | SARIT, SuttaCentral (the segmented Pali canon with aligned English and its variant apparatus), the gold-lemmatized DCS, Classical Newar (DACON) | Veda – early modern | {{ shelves["indic-expansion"].size_display }} | CC BY / CC BY-SA / NC per source |
| <span id="shelf-south-asia"></span>[South Asia](#south-asia) | The DHARMA Tamil-country and Deccan epigraphy estates, Siddham's Gupta-era inscriptions, the printed *South Indian Inscriptions* volumes, TAMILEX's critical editions of the classical Tamil canon, Project Madurai's e-texts, Ollett's Kannada and Prakrit editions, the Gurmukhī scriptural canon, the Gujarati bhakti prints | c. 3rd c. BCE – 19th c. CE | {{ shelves["south-asia"].size_display }} | CC BY / BY-SA / BY-NC-SA / PD per source |
| <span id="shelf-treebanks"></span>[Treebanks](#morphosyntactic-treebanks) | PROIEL, TOROT, UD, ISWOC: gold lemma, morphology, and syntax | 5th c. BCE – the present | {{ shelves["treebanks"].size_display }} | mostly CC BY-NC-SA |
| <span id="shelf-cuneiform"></span>[Cuneiform](#cuneiform-and-the-ancient-near-east) | ORACC, over a hundred projects: the complete State Archives of Assyria, the Achaemenid trilinguals, the ePSD2 corpora, the CC0 project pack, with aligned English translations | late 4th mill. – 4th c. BCE | {{ shelves["cuneiform"].size_display }} | CC0 |
| <span id="shelf-ancient-near-east"></span>[Ancient Near East](#cuneiform-and-the-ancient-near-east) | TLHdig Hittite and the glossed Hittite texts, the Luwian corpus, the CDLI catalog, eBL Fragmentarium, Achemenet Babylonian, SEAL, Ugaritic (CUC), Peshitta and the Syriac corpus, the British Library's Syriac manuscripts in the Digital Wright, ETCSL Sumerian literature | late 4th mill. BCE – 13th c. CE | {{ shelves["ancient-near-east"].size_display }} | CC BY / CC0 / NC / research-private per source |
| <span id="shelf-ugarit"></span>[Ugarit (Ras Shamra)](#cuneiform-and-the-ancient-near-east) | The RSTI tablet inventory: RS↔KTU concordances, findspots, published editions at line grain | Late Bronze Age | {{ shelves["ugarit"].size_display }} | CC BY-NC-SA (written grant) |
| <span id="shelf-hebrew-aramaic"></span>[Hebrew &amp; Aramaic](#hebrew-and-aramaic) | OSHB and BHSA Masoretic text, the Dead Sea Scrolls, the Sefaria Targums, the inscriptions of Israel/Palestine | c. 1000 BCE – 10th c. CE | {{ shelves["hebrew-aramaic"].size_display }} | CC BY / NC per source |
| <span id="shelf-elephantine"></span>[Elephantine](#elephantine) | The island's multilingual documentary record: Aramaic, Greek, Demotic, Egyptian, Coptic, with English translation siblings | 3rd mill. BCE – Islamic Egypt | {{ shelves["elephantine"].size_display }} | CC BY-SA |
| <span id="shelf-arabic-persian"></span>[Arabic &amp; Persian](#arabic-and-persian) | OpenITI: Quran and hadith, history and biography, fiqh, kalām and falsafa, the dīwāns and adab; the Persian classics; the DiCCAS disaster corpus | 7th c. – early modern | {{ shelves["arabic-persian"].size_display }} | CC BY-NC-SA |
| <span id="shelf-iranian-silk-road"></span>[Iranian &amp; the Silk Road](#iranian-and-the-silk-road) | The Invisible East documents, Skjærvø's Khotanese manuscripts, the trilingual Kaʿba-ye Zartošt inscription, Hafez in Perseus — and the TITUS corpora: the Avestan canon, the Pahlavi books, the Bactrian documents, the Manichaica, the Khotanese and Sogdian books, and the complete Tocharian A and B corpora | 3rd c. BCE – 14th c. CE | {{ shelves["iranian-silk-road"].size_display }} | CC BY / CC BY-SA / nc (research-private) |
| <span id="shelf-turkic-mongolic"></span>[Turkic &amp; Mongolic](#turkic-and-mongolic) | ATMO's Eastern Turki manuscripts, Street's *Secret History of the Mongols* | 13th – 20th c. | {{ shelves["turkic-mongolic"].size_display }} | CC BY-SA / use grant |
| <span id="shelf-egyptian"></span>[Egyptian](#egyptian) | The TLA sentence corpora (AES + Late Egyptian/Demotic), gold-lemmatized | late 4th mill. – 1st c. BCE | {{ shelves["egyptian"].size_display }} | CC BY-SA |
| <span id="shelf-ethiopic"></span>[Ethiopic (Gǝʿǝz)](#ethiopic-gǝʿǝz) | Beta maṣāḥǝft works incl. the Gǝʿǝz Bible; the TraCES gold-analyzed corpus with the Aksumite royal inscriptions | Aksumite – the manuscript tradition | {{ shelves["ethiopic"].size_display }} | CC BY-SA / NC |
| <span id="shelf-pre-roman-italy"></span>[Pre-Roman Italy &amp; Sicily](#pre-roman-italy-and-sicily) | CEIPoM, ItAnt, the Etruscan editions, TIR, Lexicon Leponticum, I.Sicily | 7th c. BCE – Roman | {{ shelves["pre-roman-italy"].size_display }} | CC BY per source |
| <span id="shelf-aegean"></span>[Aegean scripts](#aegean-scripts) | DĀMOS, the Mycenaean Linear B corpus; SigLA, the signs of Linear A; the Cypriot syllabic inscriptions (IG XV 1,1) | 2nd mill. BCE – Hellenistic | {{ shelves["aegean"].size_display }} | CC BY / NC per source |
| <span id="shelf-biblical-editions"></span>[Biblical editions](#biblical-editions) | Clementine Vulgate, SBL Greek New Testament, the Robinson–Pierpont Byzantine text, Tischendorf's eighth edition, World English Bible | texts to the 2nd c. CE; editions 1592–2010 | {{ shelves["biblical-editions"].size_display }} | PD / CC BY |
| <span id="shelf-old-english"></span>[Old English poetry](#old-english) | The complete Anglo-Saxon Poetic Records: Beowulf, the Exeter Book, Dream of the Rood | c. 700–1150 | {{ shelves["old-english"].size_display }} | CC BY-SA |
| <span id="shelf-middle-early-modern-english"></span>[Middle and Early Modern English](#middle-and-early-modern-english) | The Corpus of Middle English Prose and Verse; the TCP's EEBO, Evans and ECCO transcriptions — English print on both sides of the Atlantic; the Folger's EMMO manuscripts; the Stationers' Register and the Statutes of the Realm | c. 1100 – 1800 | {{ shelves["middle-early-modern-english"].size_display }} | PD / CC0 / CC BY-SA |
| <span id="shelf-slavic"></span>[Slavic](#slavic) | CCMH OCS gospel codices, the Freising Manuscripts, Early Modern Slovenian with Korpus 16's Protestant prints, the damaskini, Scripta Bulgarica, the Wikisource cones, the Ipatiev chronicle, the 1488 Prague Bible, Protestant prints, the Croatian school canon, the Serbian novel and Bible, the German Slavistics canon | c. 1000 – early 20th c. | {{ shelves["slavic"].size_display }} | CC BY / CC BY-SA / PD / NC (Freising BY-ND) |
| <span id="shelf-baltic-basque"></span>[Baltic and Basque](#baltic-and-basque) | SENIE, early written Latvian; BIM/SAHCOBA, the syntactically annotated historical Basque corpus | 16th – 18th c. CE | {{ shelves["baltic-basque"].size_display }} | CC BY / CC BY-SA |
| <span id="shelf-uralic"></span>[Uralic](#uralic) | The Old Hungarian codices and the Funeral Sermon; VKS, Old Literary Finnish, and Agricola word by word; VNSK, nineteenth-century Finnish; VAKK, Old Written Estonian; DIGAR's Estonian books in uncorrected OCR; SKVR and ERAB, the Finnic and Estonian runosongs; the Livonian parallel corpus; the GiellaLT Sámi, Meänkieli and Kven corpora; Mordvin folk poetry and the Erzya New Testament; Udmurt, Khanty and Samoyedic field texts, glossed | c. 1195 CE – the present | {{ shelves["uralic"].size_display }} | EUPL / CC BY / CC BY-SA / NC / `research_private` per source |
| <span id="shelf-chinese"></span>[Chinese libraries](#the-chinese-libraries) | Kanripo (KR1 classics – KR5 Daoist canon), the CBETA Buddhist canon (Taishō + Xuzangjing), Chinese Wikisource's censused works, the Classical↔Modern parallel corpus, the Đại Việt classical shelf | Zhou – Qing | {{ shelves["chinese"].size_display }} | CC BY-SA / CC BY-NC-SA / MIT |
| <span id="shelf-korean"></span>[Korean](#korean) | The Joseon Veritable Records and the Royal Secretariat diaries, the Goryeo histories, the Border Defense Command register, the ITKC classical originals, the Open Korean Historical Corpus, the *Yongbi eocheon ga* | Goryeo – late Joseon | {{ shelves["korean"].size_display }} | KOGL open / CC BY-NC |
| <span id="shelf-tibetan"></span>[Tibetan](#the-tibetan-canon) | The Derge Kangyur and Tengyur complete, the 84000 English translations, the MITRA sentence alignments of Sanskrit, Tibetan and Taishō Chinese scripture, the Old Tibetan documents (OTDO) and Bialek's annotated Old Tibetan Annals, the SOAS gold-POS corpus and its lemmatized Classical Tibetan Corpus | 8th c. – the 18th-c. Derge woodblocks | {{ shelves["tibetan"].size_display }} | PD / CC BY / CC BY-NC-ND (84000) / CC BY-NC-SA (MITRA) |
| <span id="shelf-japanese"></span>[Japanese](#the-japanese-reading-desk) | Aozora Bunko, the National Diet Library's classical OCR stacks, Minna de Honkoku, Japanese Wikisource, the NIJL and Genji TEI editions, the eight imperial waka anthologies word by word, ONCOJ's gold-morphology Old Japanese, NINJAL's Jesuit mission-press romanizations | 7th c. – 20th c. CE | {{ shelves["japanese"].size_display }} | open / CC BY / CC BY-SA |
| <span id="shelf-southeast-asia"></span>[Southeast Asia](#southeast-asia) | The DHARMA epigraphy of Old Khmer, Cham, Pyu and the Nusantara charters, the Old Javanese kakawin library, the Old Burmese inscriptions of Bagan, the Balinese lontar transcriptions, the Jawi-script Malay manuscripts, the Thai Collected Chronicles | c. 5th c. CE – the lontar tradition | {{ shelves["southeast-asia"].size_display }} | CC BY / CC BY-SA / PD |
| <span id="shelf-germanic"></span>[Germanic](#the-germanic-shelves) | Menotec and Menota Old Norse, Old Swedish, the Old Saxon *Heliand*, ReM, ReN and ReF (Middle High, Middle Low and Early New High German), the Deutsches Textarchiv, Old and Middle Dutch, the Rundata runic corpus, the Baltic German newspapers of Riga and Libau | c. 200 – 1969 CE | {{ shelves["germanic"].size_display }} | nc / CC BY / CC BY-SA / ODbL / `research_private` |
| <span id="shelf-africa"></span>[Africa](#africa) | Boston University's African Ajami Library (Hausa, Mandinka, Fula and Wolof manuscripts in Arabic script), the Old Nubian treebank, a public-domain shelf of nineteenth-century African-language grammars and texts | medieval Nubia – 20th c. | {{ shelves["africa"].size_display }} | PD / NC per source |
| <span id="shelf-americas"></span>[The Americas](#the-americas) | Ticha's colonial Valley Zapotec, Guaman Poma's *Nueva corónica* | 16th – 18th c. CE | {{ shelves["americas"].size_display }} | PD / CC BY-SA |
| <span id="shelf-pacific"></span>[The Pacific](#the-pacific) | The Niupepa Māori newspapers (1842–1932) page by page, the rongorongo inscriptions of Easter Island as CEIPP sign codes | the rongorongo tablets – 1932 | {{ shelves["pacific"].size_display }} | `research_private` / nc |
| <span id="shelf-isolates"></span>[Isolates](#isolates) | Modern documentary records of languages without relatives: glossed Kolyma Yukaghir narratives and Nivkh texts in three dialects | 1890s – 2022 | {{ shelves["isolates"].size_display }} | CC0 / MIT |
| <span id="shelf-reference"></span>[Reference shelf](#reference-shelf) | LSJ, Lewis &amp; Short, Bosworth-Toller, Monier-Williams, LEME's early modern English word-books, Wiktionary lexica and reconstruction dictionaries, the IE-CoR, LIV, and de Vaan etymological witnesses, the StarLing / Tower of Babel databases, three Slovenian historical dictionaries, Brückner and Nasovič, the Welsh GPC, the Hebrew and Egyptian lexica, the Sino-Japanese desk (Unihan, KANJIDIC2/JMdict, HDIC, the Chinese rime books), the Tibetan rack (Mahāvyutpatti, the Verbs Database, the Monlam headwords), Dillmann's Gǝʿǝz lexicon, DÉRom, CLICS and WOLD | reconstructed ancestors to the modern languages; compiled 19th–21st c. | {{ census.dictionary_entries_display }} entries | CC BY-SA / CC BY / CC BY-NC-SA / written grant |

## The two tiers

Every text source is filed in one of two tiers. A source belongs to the
**print tier** when nine-tenths of its dated text is from 1500 on and it
is held as the printed book itself; letters and records, editions of
older works, and the oldest written record of a language stay in the
**core**, which holds everything else, from the oldest tablets to
nineteenth- and twentieth-century literature. Every search reads the
core unless asked otherwise: `--tier print` reads the printed books
alone and `--tier all` the whole library (the assistant's tools take the
same choice as `tier`). The figures below sum each tier's sources as
listed on [Sources]({{ '/sources/' | relative_url }}), read on
{{ census.as_of }}.

| Tier | What it holds | Sources | Documents | Passages |
|---|---|---|---|---|
| Core | {{ census.tiers.core.label }} | {{ census.tiers.core.sources }} | {{ census.core_documents_display }} | {{ census.core_passages_display }} |
| Print | {{ census.tiers.print.label }} | {{ census.tiers.print.sources }} | {{ census.print_documents_display }} | {{ census.print_passages_display }} |

The print tier's sources:

| Source | Documents | Passages |
|---|---|---|
{% for slug in census.tiers.print.slugs -%}
{%- assign row = site.data.sources.sources[slug] -%}
| {{ row.name }} (`{{ slug }}`) | {{ row.documents_display }} | {{ row.passages_display }} |
{% endfor %}

## Text quality

Every source also states how its text came to be. **Edited** text was
established by an editor or a project: an edition, a curated database,
an annotated corpus. **Transcribed** text was keyed by hand from the
print or the manuscript. **Corrected OCR** is machine-read print or
handwriting that its publisher corrected; **raw OCR** is the engine's
reading as it came, with its misreadings (the long s read as f, ornament
read as letters); **machine-read** text was read from the scans by a
language model; **machine-translated** text is a machine's translation.
A source holding more than one kind is labelled by the kind that makes
up most of it. A search result whose text is not edited carries its
label, and every search and concordance can keep only the qualities
asked for (`--quality edited,transcribed`, or `--min-quality
transcribed` for that rung and better). The mass-digitised print
collections of the print tier are mostly raw OCR; the core is mostly
edited and transcribed text.

## Classical Greek literature

The Perseus Digital Library's canonical-greekLit collection: Homer, Hesiod,
the tragedians, Aristophanes, Herodotus, Thucydides, Plato, Aristotle, the
orators, Plutarch and Galen, from the Archaic period to about the third
century CE, most editions with an aligned English translation displayable
side by side. Citations follow the canonical schemes (book and line,
Stephanus pages) under stable CTS URNs. Licensed CC BY-SA.

## Post-classical Greek

The First Thousand Years of Greek project (Open Greek &amp; Latin): Athenaeus,
Philo, the church fathers, grammarians, scholia, minor historians, and
medical and mathematical writers, mostly Hellenistic through Late Antique,
with a thin English layer. Swete's Septuagint, on this shelf, is the Greek
witness of the Old Testament alignment. Licensed CC BY-SA.

## The Greek silver layer

Two machine-annotated editions of the Greek canon, Homer to early
Byzantium, kept deliberately unmerged beside the Perseus and First1K copies
of the same works: the Diorisis Ancient Greek Corpus (Vatri &amp;
McGillivray) and GLAUx (Keersmaekers, Leuven). Their lemmas and morphology
are labelled *silver* — machine-produced, excluded from gold-only search —
and make lemma search possible across the whole canon. CC BY-SA, mixed per
document.

## Classical Latin literature

Perseus canonical-latinLit: Vergil, Ovid, Horace, Cicero, Caesar, Livy,
Tacitus and Seneca, many with aligned English translations. Orthographic
variation (u/v, i/j) is folded at search, so *iuvenis*, *juvenis* and
*iuuenis* find the same word. Licensed CC BY-SA.

## The Latin–Romance continuum

Latin after antiquity and its daughter languages, held as one band. The
Latin side: digilibLT's late-antique secular prose of the second to seventh
centuries (CC BY-SA), the openMGH critical editions of the Monumenta
Germaniae Historica (CC BY), CroALa's Croatian Latinity (CC BY), and Corpus
Córporum's Patrologia Latina and wider Latin library (non-commercial). The
vernacular side: the Base de français médiéval (Old and Middle French from
the Serments de Strasbourg of 842), the MCVF and PPCHF corpora of Old and
Middle French with every sentence parsed into a tree by hand, from the
Chanson de Roland to Commynes and Marguerite de Valois (non-commercial),
FreEM's early-modern French of the sixteenth to eighteenth centuries
lemmatized word by word, Rabelais, Montaigne, the Astrée, Corneille and
Molière among it (CC BY-NC-SA and CC BY), the complete secular
Galician-Portuguese cantigas (by written grant), the Old Spanish Textual Archive, Spanish
sonnets, Portuguese literary works, the public-domain Catalan of CTILC, and
smaller Occitan, Aranese, Sardinian and Judeo-Spanish shelves — the last
three modern, labelled where an upstream says its text is synthetic. The
early modern reach: the NOSCEMUS Digital Sourcebook's scientific Latin —
over a thousand printed books of medicine, astronomy and natural history,
Kepler and Bacon among them, as uncorrected machine-read text, declared as
such (CC BY); the Socinian correspondence of the Mainz Academy edition,
1,869 letters of the Polish Brethren and their circle, 1545–1744, mostly
Latin (CC BY); and the mazarinades of the Fronde, 3,067 French pamphlets
of 1648–1653 from the Antonomaz project, classed by Moreau's bibliography
(CC BY).

## Liturgy and chant

The texts the medieval Church actually sang and prayed, held as one
cross-language shelf. The Latin side: Divinum Officium's traditional Roman
Breviary and Missal whole — propers, commons, the Vulgate psalter verse by
verse, the Martyrology and the Rule of St Benedict, from the 1888 Ratisbon
breviary through the 1960 rubrics (public-domain texts); GregoBase's
community-transcribed Gregorian repertory, some eighteen thousand chants
held as sung text with their GABC notation beside them (CC0); the Cantus
Database's chant-by-chant inventories of three hundred medieval manuscripts,
each chant as its scribe spelled it with feast, office, mode and Cantus ID
(non-commercial); and the Analecta Hymnica, the 55-volume corpus of medieval
Latin hymnody, as public-domain scans in uncorrected OCR. The Greek side:
the Greek Orthodox Archdiocese's service books — the Menaia, Octoechos,
Triodion, Pentecostarion, Horologion and Euchologion — with their red
rubrics kept apart from the sung text (public domain by the maintainer's own
statement). The Slavic side: Ponomar's Hours in Synodal Church Slavonic in
full Church Cyrillic orthography (GPL). The chant shelves share the Cantus
ID, so the same antiphon can be followed from a St Gall manuscript to its
modern Solesmes transcription.

## Documentary papyri

The Duke Databank of Documentary Papyri via papyri.info: contracts, tax
receipts, petitions, private letters, census returns, leases and court
records from Ptolemaic to early Islamic Egypt — chiefly Greek, with Coptic,
Latin, Arabic and Demotic. Leiden-convention editorial markup is preserved,
and the fragment-search index (see [Tools]({{ '/tools/' | relative_url }}))
is built over this shelf. Licensed CC BY.

## Latin inscriptions

The Epigraphic Database Heidelberg, held as a preservation snapshot of an
archived project (CC BY-SA): epitaphs, dedications, honorific and building
inscriptions and milestones from the provinces, in Latin with the Greek
bilinguals. The Epigraphic Database Roma (Sapienza, CC BY) covers Italy
itself. Both are dated and faceted — genre, material, object type, and
province or region — and Leiden rendering and fragment search apply as on
the papyri.

## Greek inscriptions

Attic Inscriptions Online (British School at Athens, CC BY-SA): the
inscriptions of ancient Attica in English translation — decrees of the
Council and People and of the demes, laws, dedications, funerary
monuments, accounts, ephebic and prytany lists — line by line with the
translators' footnotes, AIO's own Greek editions where the project has
published them, and every record dated, Pleiades-placed and carrying
its IG/SEG concordance.

## Armenian inscriptions

ArmEpiC, the Armenian Epigraphic Corpus (EPFL): the ArtsakhEpiC
collection — the inscriptions of the monasteries, churches, bridges
and cross-stones of Artsakh, most from the thirteenth century. Donation
records of the abbots and princes of Khachen at Gandzasar and Dadivank,
building texts, khachkars raised for the souls of the dead, and
memorial lines asking passers-by for their prayers, each stone
transcribed diplomatically with its letter-numerals as carved, every
word lemmatized, the findspots mapped and the dates typed. Written
Classical Armenian (grabar) with Middle Armenian vernacular features.

## Georgian inscriptions

The Epigraphic Corpus of Georgia (Institute of Linguistic Studies, Ilia
State University): the inscriptions of Georgia and its historical
neighbourhood — Tao-Klarjeti, Dagestan, the Holy Land. The Aramaic texts
of Armazi and Dedoplis Gora, the Greek of the late-antique tombs, and the
Georgian inscriptions of churches, crosses and fortresses from the fifth
century through the late Middle Ages, with Hebrew epitaphs and Armenian
and Latin pieces beside them. Each is a full EpiDoc edition: the
asomtavruli and nuskhuri transcribed into Mkhedruli with abbreviations
expanded and every word lemmatized, a Georgian and often an English
translation, commentary, bibliography, find-place, date, support and
script. CC BY-NC-SA.

## Classical Armenian

Two bodies of grabar, the classical written language. The Bible in the
Constantinople edition of 1895, as the Arak29 Foundation serves it:
seventy-five books, the deuterocanonical ones among them, every word
with its dictionary form, its grammatical tag and an English gloss, and
the edition's notes beside the verses. And the Digital Matenagirk
Hayots of the GREgORI project at Louvain: the thirteen authors of the
fifth century, the first century of Armenian writing — Koriun's Life of
Mashtots, the Epic Histories, Agathangelos, Eznik, Ełišē, Movsēs
Xorenacʿi, Łazar Pʿarpecʿi and the homilists — read from the printed
pages by machine and lemmatized automatically, cited by the page of the
edition.

## Celtic

CorPH, the Corpus PalaeoHibernicum (Maynooth): Early Irish of the seventh to
tenth centuries — the Annals of Ulster, Adomnán's Vita Columbae, Blathmac,
the Milan, St Gall and Würzburg glosses, law, poetry and computus —
gold-lemmatized, with the glosses' Latin marked token by token. RIIG
(Ausonius, Bordeaux, CC BY): Gaulish inscriptions in Gallo-Greek and
Gallo-Latin scripts with French translations. Ogham in 3D (DIAS / Maynooth):
ogham stones in Ogham script with transliteration layers, held
non-commercial because its two published license statements conflict.
Cornish from Multilingual Wikisource: the Old Cornish *Vocabularium
Cornicum* of about 1100; the Middle Cornish *Ordinalia*, *Beunans
Meriasek*, the *Creacon of the World*, *Pascon agan Arluth* and Tregear's
homilies; and the Late Cornish of Lhuyd, Bodinar and Pryce — nineteenth-
century editions hand-keyed by Wikisource contributors (public-domain
texts, CC BY-SA transcription). Irish and Welsh dictionary extracts and
the Old Irish treebanks complete the shelf.

## Coptic

Coptic Scriptorium: the complete Sahidic and Bohairic New Testaments,
monastic and patristic prose and hagiography, with upstream gold
lemmatization. The two New Testaments are witnesses in the alignment hub,
and the corpus's language-of-origin tags make Coptic's Greek loanwords
searchable. CC BY per document; the source is held at the non-commercial
class.

## Sanskrit

GRETIL, the Göttingen Register of Electronic Texts in Indian Languages: the
Vedic saṃhitās, the Rāmāyaṇa, the purāṇas, kāvya, dharmaśāstra, philosophy
and the technical traditions. Vedic accents are preserved; commentary
layers are separately citable (kārikā against vṛtti). Licensed CC
BY-NC-SA, for non-commercial research use.

## The Indic expansion

The Digital Corpus of Sanskrit (Hellwig, CC BY), with human-verified sandhi
splitting, lemmatization and morphology — the gold Sanskrit lemma layer.
SARIT's scholarly TEI editions of works GRETIL lacks, including a complete
Southern-Recension Mahābhārata. SuttaCentral's whole Pali Tipiṭaka in roman
script (mostly CC0), with English translations on the same segments and the
variant readings, print-edition concordances and translators' notes of its
apparatus. DACON (CC BY): Classical Newar manuscripts, morphosyntactically
annotated.

## South Asia

The DHARMA project's epigraphy of the Tamil country and the Deccan (Tamil,
Telugu, Kannada, Sanskrit, Prakrit; Śaka and Kollam era dates converted to
CE), Siddham's Gupta-era inscriptions, and the printed *South Indian
Inscriptions* volumes with their original editors credited. The literary
canon: TAMILEX (Hamburg) critical editions of the Caṅkam anthologies, the
Tirukkuṟaḷ with its commentators, Tolkāppiyam and the devotional canons,
with a gold word-segmentation layer; Project Madurai's e-texts; Andrew
Ollett's Kannada and Prakrit editions; the Gurmukhī scripture of the Sikh
canon at line grain; and nineteenth-century Gujarati bhakti prints. CC BY,
BY-SA, BY-NC-SA or public domain per source.

## Morphosyntactic treebanks

Gold-standard annotation — lemma, morphology and dependency syntax per
token — from four families: PROIEL (the New Testament in Greek, Latin,
Gothic, Classical Armenian and Old Church Slavonic, with classical prose),
TOROT (Old East Slavic and OCS), ISWOC (Old English prose), and the
ancient-language treebanks of Universal Dependencies, from Vedic Sanskrit
and Hittite to Old Irish, Classical Chinese, Old Icelandic, Old Turkic and
the Jesuit-era Tupinambá and Old Guaraní, with the Meiji Japanese of the
*Meiroku zasshi* (1874–1875) and eighteen Uralic treebanks, historical
and modern. With the gold layers of the other
shelves they feed a gold lemma index of **{{ census.gold_lemmas_m }} million
rows in {{ census.gold_languages }} languages** (as of {{ census.as_of }}).
Mostly CC BY-NC-SA.

## Cuneiform and the Ancient Near East

ORACC (CC0), over a hundred projects: the complete State Archives of
Assyria, the Achaemenid royal trilinguals (Old Persian and Elamite), the
ePSD2 corpora and the CC0 project pack, with gold lemmatization for Akkadian
and Sumerian and English line by line. Around it: the CDLI universal
catalog (proto-cuneiform to the Achaemenids, by open grant); the TLHdig
Hittite corpus (CC BY, its candidate morphology at the silver tier) and a
glossed Hittite corpus with German translations; the Annotated Corpus of
Luwian Texts (Hieroglyphic Luwian, by the editor's grant); the eBL
Fragmentarium with English, cross-linked to CDLI; the Electronic Text Corpus
of Sumerian Literature; Achemenet's Babylonian texts (CC BY); SEAL, early
Akkadian literature (scholarly-use grant); and the Copenhagen Ugaritic
Corpus. The Ras Shamra Tablet Inventory (OCHRE, written grant, CC
BY-NC-SA) is the inventory of Ugarit: one record per inscribed object, with
RS↔KTU/CTA/UT concordances, findspots, and line-grain editions where
published. Beside the Syriac texts stands the Digital Wright
(Syriaca.org, CC BY): Wright's catalogue of the 577 Syriac manuscripts of
the British Library, from fifth-century books on — contents work by work,
hands and scripts, colophon dates, origins, and the Syriac rubrics,
incipits, colophons and scribal notes re-keyed.

## Egyptian

The Thesaurus Linguae Aegyptiae's datasets (CC BY-SA): gold-lemmatized
sentences from the Pyramid Texts to the literary canon, plus Late Egyptian
and the only bulk Demotic anywhere, with the Ägyptische Wortliste as the
dictionary and the Comprehensive Coptic Lexicon, whose Egyptian↔Coptic
crosswalk follows a word across the whole span.

## Hebrew and Aramaic

The Masoretic text of the Leningrad Codex byte-verbatim (OSHB, with
morphology and ketiv/qere) and the ETCBC BHSA with clause and phrase syntax;
the Dead Sea Scrolls (Abegg's CC BY-NC grant), linked to Hebrew Bible
lexemes; the verse-aligned Sefaria Targums; the Peshitta Old Testament and
the Digital Syriac Corpus (CC BY), whose Classical Syriac carries
automatic lemmas matched against SEDRA's word forms since December 2026,
labelled silver; the lexica that resolve every word to its
BDB entry, and the UBS Semantic Dictionary; and the inscriptions of
Israel/Palestine. CC BY or non-commercial per source.

## Elephantine

The multilingual documentary record of one island community, from the
Berlin ERC papyri and ostraca database (Ägyptisches Museum und
Papyrussammlung, CC BY-SA): Imperial Aramaic from the Judean garrison's
archives, Greek, Demotic, earlier Egyptian, Coptic, Arabic, Latin and
Phoenician, with English translations displayable line by line, and dates
and genre, material and object-type facets where recorded.

## Arabic and Persian

The OpenITI corpus, the premodern Islamicate library: Quran and hadith,
history and biography, fiqh, kalām and falsafa, the dīwāns and adab, with
the Persian classics (Ḥāfiẓ, Niẓāmī, ʿAṭṭār, Ibn Sīnā). Passages are cited
by volume, page and paragraph; Arabic-script search ignores tashkeel and
bridges the Persian and Arabic keyboards. Beside it: the KITAB text-reuse
alignments, the DiCCAS disaster accounts, and the al-Ṯurayyā gazetteer.
Licensed CC BY-NC-SA — non-commercial research use, never redistributed.

## Iranian and the Silk Road

Oxford's Invisible East corpus (CC BY): documents of the medieval
Islamicate East in New Persian, Sogdian, Bactrian, Judeo-Persian, Middle
Persian and Arabic. Skjærvø's catalogue of the Khotanese manuscripts in the
British Library (CC BY); the Kaʿba-ye Zartošt inscription aligned in Middle
Persian, Parthian and Greek; Ḥāfeẓ in Perseus. From the TITUS project
(Frankfurt), held non-commercial as private research material: the Avestan
canon, the Pahlavi books, the Bactrian documents, the Manichaica, the
Khotanese and Sogdian books, and the complete Tocharian A and B corpora,
including two Tumshuqese leaves.

## Turkic and Mongolic

ATMO (Indiana University and Lund University Library, CC BY-SA): Eastern
Turki manuscripts of the eighteenth to twentieth centuries, Perso-Arabic
text with a Latin transliteration on every line. Beside it, the Old Turkic
treebank, Old Turkic, Old Uyghur and Chagatai dictionary extracts, and the
West Old Turkic loanword dictionary. For Mongolic: John C. Street's
romanized *Secret History of the Mongols* (Monumenta Altaica, by the
maintainer's grant), at Street's own numbering.

## Ethiopic (Gǝʿǝz)

Beta maṣāḥǝft (Hiob-Ludolf-Zentrum, Hamburg, CC BY-SA): the text-bearing
works of its catalog, including the Gǝʿǝz Bible. TraCES (ERC, Hamburg): a
gold morphologically analyzed corpus — the Gospel of Matthew, the Kebra
nagast, the chronicle of ʿAmda Ṣǝyon, the Testamentum Domini and the
Aksumite royal inscriptions — each token linked to its entry in Dillmann's
*Lexicon linguae aethiopicae* on the reference shelf.

## Pre-Roman Italy and Sicily

The OpenEtruscan inscriptions with English and the ETP glossary; CEIPoM's
lemmatized epigraphy of the peninsula (Oscan, Umbrian with the Iguvine
Tables, Venetic, Messapic, South Picene, Faliscan, archaic Latin); Corpus
ItAnt's critical editions; the Lexicon Leponticum and Raetic corpora from
Vienna; and I.Sicily across all the languages of ancient Sicily. CC BY per
source.

## Aegean scripts

DĀMOS, the Mycenaean Linear B corpus; SigLA, the signs of Linear A; and the
Cypriot syllabic inscriptions of IG XV 1,1. CC BY or non-commercial per
source.

## Biblical editions

The editions that serve the alignment hub: the Clementine Vulgate (public
domain), the SBL Greek New Testament (CC BY) and the World English Bible
(public domain), with two more Greek New Testaments: the Byzantine text
form of most medieval manuscripts as Robinson and Pierpont edited it (CC0),
and Tischendorf's eighth critical edition of 1869–1872, built above all on
Codex Sinaiticus (public domain), both parsed word by word. A Gospel citation renders across every registered New
Testament witness; the Old Testament runs Masoretic text ↔ Septuagint ↔
Vulgate ↔ English ↔ Targum Onkelos ↔ Peshitta, with the Greek/Hebrew Psalm
numbering mapped explicitly.

## Old English

The complete Anglo-Saxon Poetic Records — Beowulf, the Junius Manuscript,
the Vercelli Book, the Exeter Book, the Paris Psalter and the Minor Poems —
cited by the printed line numbers (CC BY-SA), beside the ISWOC prose
treebank and the Bosworth-Toller dictionary with æ/þ/ð-tolerant lookup.

## Slavic

The Old Church Slavonic gospel codices in the Helsinki CCMH transliteration
(Zographensis, Marianus, Assemanianus, Savvina kniga) beside the
PROIEL/TOROT editions; the Freising Manuscripts in three transcription
layers with modern translations (CC BY-ND, held at the strictest access
class); Early Modern Slovenian print (goo300k, gold-annotated, and IMP); the
damaskini (CLARIN.SI, CC BY-SA), Balkan Slavic witnesses with English.
Beyond them: Wikisource collections from Serbian epic song to the Old East
Slavic chronicles, each admitted under written public-domain rules;
Scripta Bulgarica (CC BY-NC-SA); the Ipatiev chronicle; the 1488 Prague
Bible; the Slovene and Croatian Protestant prints, now joined by Korpus 16 —
the whole printed output of the Slovene Reformation, 45 books of 1550–1595
from Trubar's first Slovene book to Dalmatin's Bible, double-keyed against
the prints (CC BY-SA); the Croatian school canon; the Serbian ELTeC novels and the Vuk–Daničić Bible; and the German
Slavistics canon as a reference shelf.

## Baltic and Basque

SENIE, early written Latvian of 1507–1800, and BIM/SAHCOBA, the
syntactically annotated historical Basque corpus from Etxepare's 1545
*Linguae Vasconum Primitiae* to the late eighteenth century. CC BY-SA and
CC BY.

## Uralic

The written Finnic languages from their first prints: VKS, the Corpus of
Old Literary Finnish (Agricola's works of the 1540s to 1810, the 1642
Bible, the laws, sermons and almanacs; EUPL); VAKK, the Corpus of Old
Written Estonian (the 1535 catechism, the seventeenth-century prints and
sermons, the 1739 Bible and the parish-court protocols; non-commercial);
and the Estonian books of the National Library of Estonia's DIGAR, 1620s
to the twentieth century, in uncorrected OCR (CC BY-SA). Beside them:
VNSK, the Corpus of Early Modern Finnish, the written Finnish of the
nineteenth century from Lönnrot and Kivi to the weeklies and the Grand
Duchy's decrees (EUPL); the oral poetry, SKVR's *Old Poems of the Finnish
People*, Karelian, Ingrian, Votic, Veps and Finnish runosongs recorded
1564–1939 (CC BY), and ERAB, the Estonian runosong database of the
Estonian Literary Museum (no licence stated; held for private research);
and the GiellaLT corpora of eight Sámi languages, Meänkieli and Kven, with
the North Sámi Bible of 1895 and the early Sámi newspapers beside modern
prose (credit Giellatekno and Divvun). Agricola's nine works of
1543–1552 come annotated word by word at the University of Turku (CC
BY-ND, private research), and the Livonian parallel corpus of the
University of Tartu sets every digital Livonian text beside Latvian,
Estonian and English (CC BY-NC-SA).

Old Hungarian arrives whole: the 47 codices of 1440–1539 — the Jókai
Codex, the Hussite Bible, the Jordánszky Bible, the Érdy sermons — in
the diplomatic transcription of the Hungarian Generative Diachronic
Syntax project (CC BY), and beside them the Funeral Sermon and Prayer of
about 1195, the Old Hungarian Lament of Mary, 244 letters and five New
Testaments of 1536–1626. Further east: Mordvin songs and laments
collected 1889–1912 and printed in eight volumes (non-commercial), the
first Erzya New Testament of 1821–1827 (public domain), the Udmurt,
Khanty and Tundra Nenets texts that Munkácsi, Wichmann, Paasonen,
Steinitz and Lehtisalo took down (held for private research), and the
Hamburg INEL corpora of Kamas, Nenets, Enets, Nganasan and Selkup, every
sentence glossed morpheme by morpheme (CC BY-NC-SA). The family's
comparative layer (the UraLex cognate sets, the Proto-Uralic, Proto-Finnic
and Proto-Saami Wiktionary shelves, Paasonen's Mordvin dictionary, the
GiellaLT dictionaries of the small Finnic languages, the Uralic
Wiktionary shelves and the West Old Turkic loans into Hungarian) sits on
the reference shelf, and eighteen Uralic treebanks among the Universal
Dependencies treebanks. The
[Uralicist's desk]({{ '/axis/uralic/' | relative_url }}) gathers them all;
Mari and Mansi have so far only their dictionary shelves.

## The Chinese libraries

The Kanseki Repository (Kyoto; the KR1 classics through the KR5 Daoist
canon) and the CBETA Buddhist canon (Taishō and Xuzangjing), with Chinese
Wikisource's censused works, the NiuTrans Classical↔Modern parallel corpus
(its modern side web-crawled, and labelled so) and the Đại Việt classical
shelf. The character instruments — Unihan, the BabelStone IDS
decompositions, Baxter-Sagart Old Chinese, the rime books, the Heian HDIC
dictionaries, the Thesaurus Linguae Sericae — feed the `nabu char` card.
Traditional, simplified and variant spellings fold together at search. CC
BY-SA, CC BY-NC-SA or MIT per source.

## Korean

The open datasets of the National Institute of Korean History and the
Institute for the Translation of Korean Classics (KOGL, free use with
credit): the Veritable Records of the Joseon Dynasty, the Daily Records of
the Royal Secretariat, the two Goryeo histories, the Border Defense Command
register and the ITKC's classical originals in hanmun. Beside them, the
Open Korean Historical Corpus's historical slice (CC BY-NC) and, from Korean
Wikisource, the *Yongbi eocheon ga* of 1447 in Middle Korean.

## The Tibetan canon

The Derge Kangyur and Tengyur, complete and public domain, cited by page and
line with the carving variants preserved; the 84000 English translations
(CC BY-NC-ND); Old Tibetan Documents Online (ILCAA, Tokyo, CC BY) —
Dunhuang manuscripts, imperial pillar inscriptions and the Old Tibetan
Annals and Chronicle, the Annals also in Joanna Bialek's hand annotation
morpheme by morpheme (CC BY); and the SOAS Classical Tibetan corpus with gold
part-of-speech tags, its four texts and Tāranātha's History of Buddhism in
India also in the Classical Tibetan Corpus, every word lemmatized by
lexicon lookup, with English beside Milarepa, Marpa and the Sutra of the
Wise and the Foolish (CC BY). The dictionary rack sits on the reference shelf.

## The Japanese reading desk

Aozora Bunko's public-domain modern literature, with ruby readings kept as
annotations and old character forms reachable from modern ones (国 finds 國);
the National Diet Library's classical books as labelled machine OCR; Minna
de Honkoku's citizen transcriptions (CC BY-SA); Japanese Wikisource from
Asuka to Edo; the NIJL TEI *Kokinshū* and *Man'yōshū*; Ikeda Kikan's
critical *Genji*; the Hachidaishū, the eight imperial waka anthologies
from the *Kokinshū* to the *Shinkokinshū*, every poem cut into words by
hand with its dictionary form and thesaurus classes (Yamamoto and
Hodošček, CC BY); ONCOJ's gold-morphology Old Japanese; and NINJAL's
transcriptions of the Jesuit mission press — the 1592 *Feiqe no
monogatari*, Aesop of 1593 and the 1596 *Contemptus Mundi*, Late Middle
Japanese printed in the mission's own phonetic romanization, with the
1603 *Nippo Jisho* headwords on the reference shelf. From Aozora
Bunko, only copyright-expired works are taken.

## Southeast Asia

The DHARMA project's epigraphy of Old Khmer, Champa, the Pyu city-states and
the Nusantara charters (Old Javanese, Old Malay, Old Sundanese), with the
Old Javanese kakawin library; the Old Burmese inscriptions of Bagan; the
Old Javanese Wordnet. The manuscript shelves: Balinese palm-leaf lontars in
Balinese script, the Jawi-script Malay manuscripts of the Leiden and
British Library collections, and the Thai Collected Chronicles. CC BY, CC
BY-SA or public domain per source.

## The Germanic shelves

North: the Menotec and Menota Old Norse manuscripts and treebanks (with the
Poetic Edda of Codex Regius), the Fornsvenska textbanken, the Old Icelandic
IcePaHC treebank, and Rundata's Scandinavian runic inscriptions with their
normalisations and translations. West: the Old Saxon *Heliand*, the
reference corpora of Middle High German (ReM), Middle Low German (ReN) and
Early New High German (ReF), the Deutsches Textarchiv's German print from
1473 to 1969, the Wolfenbüttel Grand Tour journals — four German travel
diaries of 1652–1702 edited from the manuscripts — the Baltic German
newspapers of Riga and Libau (the *Rigasche Zeitung*, the *Düna-Zeitung*,
the *Libausche Zeitung*, the *Rigasche Rundschau* and its illustrated
supplement, 1802–1939, from the National Library of Latvia in uncorrected
Fraktur OCR), and Old and Early Middle Dutch (held for private research
only). East: Wulfila's Gothic on
the PROIEL treebank. CC BY, CC BY-SA, ODbL or non-commercial per source.

## Middle and Early Modern English

The Corpus of Middle English Prose and Verse (University of Michigan, public
domain), from Chaucer to the mystery plays, and the Text Creation
Partnership's hand-keyed transcriptions on both sides of the Atlantic:
EEBO-TCP, the first printed books in English, 1473 to 1700; Evans-TCP,
everything printed in British America 1639 to 1800 — sermons, broadsides,
the Revolutionary pamphlet war, the first American novels; and ECCO-TCP,
the keyed selection from eighteenth-century British print — Defoe, Swift,
Pope, Johnson, Hume (all CC0; no page images are held). Beside the print,
the Folger's Early Modern Manuscripts Online: a hundred English manuscripts
of 1552–1697 transcribed word by word, with regularized spelling as an
annotation layer (CC BY-SA). The trade's own ledger stands beside its
output: the Stationers' Register Online (CREATe, University of Glasgow),
the copy entries of Registers A–D, 1557–1640 — who proposed to print what,
licensed by whom, for what fee. And the law the trade worked under:
Statutes of the Realm, volumes 5–7, the Acts of Parliament 1625–1701 in
Raithby's Record Commission edition via British History Online, from the
Petition of Right to the Act of Settlement (public domain, per page).

## Africa

Boston University's African Ajami Library — Hausa, Mandinka, Fula and Wolof
manuscripts in Arabic script — the Old Nubian treebank, and a public-domain
shelf of nineteenth-century African-language grammars and texts. Public
domain or non-commercial per source.

## The Americas

Ticha (Haverford College, CC BY-SA): colonial Valley Zapotec in TEI —
Córdova's 1578 *Arte*, Agüero's 1666 *Miscelaneo*, and notarial testaments,
each marked as original or period translation. The Royal Danish Library's
public-domain Guaman Poma, *Nueva corónica y buen gobierno*, page by page in
Spanish with Quechua and Aymara passages. The Tupinambá and Old Guaraní
treebanks ride the Universal Dependencies shelf.

## The Pacific

The Niupepa collection (New Zealand Digital Library, University of
Waikato): the Māori-language newspapers of 1842–1932, read page by page
in the collection's OCR text with the period orthography kept — Te
Karere O Nui Tireni through the government and Kīngitanga press to Te
Toa Takitini; a paced harvest held for local research with the
collection and the NZDL credited. Beside it, the rongorongo
inscriptions of Easter Island: every surviving inscribed object as
Barthel-system sign codes from the CEIPP corpus on kohaumotu.org —
codes, not readings; the script is undeciphered. The Pacific mission
Bibles ride the biblical-editions shelf (ebible-pacific).

## Isolates

Languages with no known relatives and little or no written history. What
the library holds for them is modern documentary record — fieldwork and
records from the 1890s to the twenty-first century, not ancient text — kept for
comparative work, with the period of each recording stated. Kolyma
Yukaghir: thirty-five narratives, folk tales, family memories and songs
of the land told by Agaf'ya Shadrina, Akulina Sleptsova and Mariya
Turpanova, recorded 1997–2007 in Kolymskoe and Nelemnoe and edited by Iku
Nagasaki, each sentence glossed and translated into Russian, English and
Japanese (CC0). Nivkh: thirty-four texts in the Amur, Sakhalin and
Schmidt dialects, from Sternberg's tales of the 1890s to newspaper pieces
of 2022, each sentence segmented, glossed and translated into Russian
(Moscow State University; MIT). The isolates' word lists and Wiktionary
shelves sit on the reference shelf.

## Reference shelf

Dictionaries as structured data rather than page images —
**{{ census.dictionary_entries_display }} entries** as of {{ census.as_of }}.
The classical and older-language lexica: Liddell-Scott-Jones, Lewis &amp;
Short, Bosworth-Toller, Monier-Williams, the Welsh GPC, Dillmann's Gǝʿǝz
lexicon, the Hebrew and Egyptian lexica, the Sino-Japanese character
dictionaries and rime books, and the Tibetan rack (the Mahāvyutpatti, the
Verbs Database, the Monlam headwords). The etymological witnesses:
Wiktionary-derived lexica and reconstruction dictionaries with descendant
trees, IE-CoR, LIV, de Vaan's Latin, DÉRom's Proto-Romance, and the StarLing
/ Tower of Babel databases (by written grant, each compiler credited).
Further: three Slovenian historical dictionaries, Brückner's Polish and
Nasovič's Belarusian, and the typological databases CLICS and WOLD. The
early modern English word-books arrived whole with LEME (University of
Toronto, CC BY): over three hundred dictionaries, glossaries and herbals of
c. 1475–1755, each in the print's own spelling — Elyot, Florio, Cawdrey,
Cotgrave, Blount, Bailey, Johnson.
Dictionary citations resolve to live passages where the cited work is held:
the LSJ entry for μῆνις points at *Iliad* 1.1.

## The local shelves

The library's {{ census.local_shelves }} local shelves hold material that is
authored, acquired or computed rather than downloaded: per-language dossiers
feeding the `nabu language` cards; your own PDFs, scans and offprints,
filed as page-cited collections through `nabu ingest` (see
[Tools]({{ '/tools/' | relative_url }})) and never served or redistributed; a
curated description of every registered source; your own notes on any
citable URN through `nabu note`; and the raw output of the local
lemmatization campaigns, from which the silver lemma tier is projected.
Their contents and counts are deliberately absent from this site.
