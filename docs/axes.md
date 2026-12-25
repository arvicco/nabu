# Research axes — the library's desks

The library is one flat list of corpora (the shelf map is
[docs/library.md](library.md); the code-per-language table is
[languages.md](languages.md)). This page is the other view of the same
sources: the **research axes** — the owner's scholarly desks, each a hat a
reader puts on to work one tradition, and the sources that serve it.

An axis is not a folder. It is a **tag** over the source list, and a source
wears every tag it serves — the Vulgate sits at the Classicist's desk for
its Latin and at the Biblical scholar's for its scripture; the UD treebanks
answer to a dozen desks at once. Multi-membership is the point, not an
accident to be tidied away.

Everything below documents **shipped behaviour** — the thirty-two desks
defined in `config/axes.yml`, their memberships declared per source in
`config/sources/`, and the three command surfaces that read them. The
desk listing on this page is not hand-maintained: it is a projection of the
live registry, and a gate test (`test/docs/axes_page_test.rb`) fails the
build if the page and the registry ever disagree.

## What an axis is

- **Tags, not folders.** A source belongs to an axis by declaring it in the
  list-valued `axes:` key on its `sources.yml` row — one source, many axes.
  No axis owns a source; each merely serves it. A source appears under
  every axis it serves, and the surfaces say so once rather than pretending
  a shelf lives in a single place.

- **Dual-membership is deliberate.** Where a shelf answers two traditions,
  it is **tagged twice, never folded** — the honest choice over inventing a
  parent category. TLHdig's Hittite tablets ride both `cuneiform` and
  `hittite` (owner ruling D35-d — the lines are cuneiform script and they
  are Hittite language, so both desks are true). The reconstruction shelves
  sit on `etym` while their per-language lanes ride their own language
  desks. Every source declares at least one axis; an axis name may never
  equal a source slug, which is what lets `nabu sync <name>` resolve a bare
  name to a desk without ambiguity.

- **Whole-source membership, honest partial-fit notes.** Membership is at
  the grain of the whole source — there are no per-document axes in v1. When
  only part of a shelf truly belongs, the fit is stated in the desk's
  description rather than faked with a partition: GRETIL rides `buddhist`
  although only part of its Sanskrit shelf is Buddhist, and the
  reconstruction and treebank shelves ride several desks whole. The note is
  the honesty; the partition would be the lie.

## The desks

Thirty-two desks, in the ratified order of `config/axes.yml` (which is also
the order the command surfaces render). Each leads with its **persona** —
the hat's one-line self-description, printed verbatim by `nabu list --axis`
and `nabu sync` — then the membership rationale, then the member slugs the
registry currently tags to it.

### classical

> The Classicist — Greek and Latin letters read whole, Homer to the late grammarians.

The Greco-Roman literary lane: the Perseus canons and First1KGreek, Diorisis, LSJ and Lewis & Short, the grc/lat treebanks, and the Vulgate wearing its Latin-literature hat beside its scripture one.

**Members** (67): `abbott-smith`, `aio`, `analecta-hymnica`, `ashli`, `bailly`, `cgpg`, `ciham-liber`, `cllg-freed`, `cllg-sc`, `comma`, `corpus-corporum`, `corpus-thomisticum`, `croala`, `csel`, `damos`, `dbbe`, `dbbe-gold`, `dfhg`, `dge`, `digiliblt`, `digiliblt-tei`, `diorisis`, `dprr`, `ducange`, `e-rara`, `ennius`, `etrulab`, `first1k-greek`, `formulae-open`, `georges`, `glaux`, `glossga`, `glt`, `htromance-latin`, `hypotactic`, `ig-cyprus`, `ircyr`, `irt`, `josephus-latin`, `lasla`, `latin-wordnet-circse`, `latin-wordnet-exeter`, `lexica`, `ligre`, `lila`, `linear-a-accounting`, `matenagirk`, `mqdq`, `noscemus`, `openmgh`, `papygreek`, `pdlrefwk`, `pedecerto`, `perseus-greek`, `perseus-latin`, `perseus-latin-treebank`, `proiel`, `pta`, `sigla`, `stepbible-lexicons`, `suda-translations`, `ud`, `usep`, `vulgate`, `wellcome`, `wiktionary-grc`, `wiktionary-la`
**Members** (67): `abbott-smith`, `aio`, `analecta-hymnica`, `ashli`, `bailly`, `cgpg`, `cllg-freed`, `cllg-sc`, `comma`, `corpus-corporum`, `corpus-thomisticum`, `croala`, `csel`, `damos`, `dbbe`, `dbbe-gold`, `dfhg`, `dge`, `digiliblt`, `digiliblt-tei`, `diorisis`, `dprr`, `ducange`, `e-rara`, `ennius`, `etrulab`, `first1k-greek`, `formulae-open`, `georges`, `glaux`, `glossga`, `glt`, `htromance-latin`, `hypotactic`, `ig-cyprus`, `ircyr`, `irt`, `josephus-latin`, `lasla`, `latin-wordnet-circse`, `latin-wordnet-exeter`, `lexica`, `ligre`, `lila`, `linear-a-accounting`, `matenagirk`, `mqdq`, `noscemus`, `openmgh`, `papygreek`, `papyri-wl`, `pdlrefwk`, `pedecerto`, `perseus-greek`, `perseus-latin`, `perseus-latin-treebank`, `proiel`, `pta`, `sigla`, `stepbible-lexicons`, `suda-translations`, `ud`, `usep`, `vulgate`, `wellcome`, `wiktionary-grc`, `wiktionary-la`
**Members** (67): `abbott-smith`, `aio`, `analecta-hymnica`, `ashli`, `bailly`, `capitularia`, `cgpg`, `cllg-freed`, `cllg-sc`, `comma`, `corpus-corporum`, `corpus-thomisticum`, `croala`, `csel`, `damos`, `dbbe`, `dbbe-gold`, `dfhg`, `dge`, `digiliblt`, `digiliblt-tei`, `diorisis`, `dprr`, `ducange`, `e-rara`, `ennius`, `etrulab`, `first1k-greek`, `formulae-open`, `georges`, `glaux`, `glossga`, `glt`, `htromance-latin`, `hypotactic`, `ig-cyprus`, `ircyr`, `irt`, `josephus-latin`, `lasla`, `latin-wordnet-circse`, `latin-wordnet-exeter`, `lexica`, `ligre`, `lila`, `linear-a-accounting`, `matenagirk`, `mqdq`, `noscemus`, `openmgh`, `papygreek`, `pdlrefwk`, `pedecerto`, `perseus-greek`, `perseus-latin`, `perseus-latin-treebank`, `proiel`, `pta`, `sigla`, `stepbible-lexicons`, `suda-translations`, `ud`, `usep`, `vulgate`, `wellcome`, `wiktionary-grc`, `wiktionary-la`
**Members** (67): `abbott-smith`, `aio`, `analecta-hymnica`, `ashli`, `bailly`, `cgpg`, `cllg-freed`, `cllg-sc`, `comma`, `corpus-corporum`, `corpus-thomisticum`, `cremma-medii-aevi`, `croala`, `csel`, `damos`, `dbbe`, `dbbe-gold`, `dfhg`, `dge`, `digiliblt`, `digiliblt-tei`, `diorisis`, `dprr`, `ducange`, `e-rara`, `ennius`, `etrulab`, `first1k-greek`, `formulae-open`, `georges`, `glaux`, `glossga`, `glt`, `htromance-latin`, `hypotactic`, `ig-cyprus`, `ircyr`, `irt`, `josephus-latin`, `lasla`, `latin-wordnet-circse`, `latin-wordnet-exeter`, `lexica`, `ligre`, `lila`, `linear-a-accounting`, `matenagirk`, `mqdq`, `noscemus`, `openmgh`, `papygreek`, `pdlrefwk`, `pedecerto`, `perseus-greek`, `perseus-latin`, `perseus-latin-treebank`, `proiel`, `pta`, `sigla`, `stepbible-lexicons`, `suda-translations`, `ud`, `usep`, `vulgate`, `wellcome`, `wiktionary-grc`, `wiktionary-la`
**Members** (67): `abbott-smith`, `aio`, `analecta-hymnica`, `ashli`, `bailly`, `cag-tei`, `cgpg`, `cllg-freed`, `cllg-sc`, `comma`, `corpus-corporum`, `corpus-thomisticum`, `croala`, `csel`, `damos`, `dbbe`, `dbbe-gold`, `dfhg`, `dge`, `digiliblt`, `digiliblt-tei`, `diorisis`, `dprr`, `ducange`, `e-rara`, `ennius`, `etrulab`, `first1k-greek`, `formulae-open`, `georges`, `glaux`, `glossga`, `glt`, `htromance-latin`, `hypotactic`, `ig-cyprus`, `ircyr`, `irt`, `josephus-latin`, `lasla`, `latin-wordnet-circse`, `latin-wordnet-exeter`, `lexica`, `ligre`, `lila`, `linear-a-accounting`, `matenagirk`, `mqdq`, `noscemus`, `openmgh`, `papygreek`, `pdlrefwk`, `pedecerto`, `perseus-greek`, `perseus-latin`, `perseus-latin-treebank`, `proiel`, `pta`, `sigla`, `stepbible-lexicons`, `suda-translations`, `ud`, `usep`, `vulgate`, `wellcome`, `wiktionary-grc`, `wiktionary-la`

### romance

> The Romanist — the Latin-to-vernacular continuum, charter Latin to Roland to the troubadours.

The Latin-to-vernacular continuum: CroALa's medieval and neo-Latin opens the desk; late-antique prose, the MGH critical editions, and the Old French treebanks and texts join as their shelves land.

**Members** (68): `alim`, `analecta-hymnica`, `aranese`, `bdcamoes`, `bfm`, `biblia-medieval`, `bim-sahcoba`, `cantigas`, `cantus`, `castilian-htr`, `ciham-fabliaux`, `ciham-liber`, `cometa`, `comma`, `corpus-corporum`, `corpus-thomisticum`, `cremma-medieval`, `croala`, `ctilc`, `cv-sardinian`, `derom`, `digiliblt`, `digiliblt-tei`, `disco`, `divinum-officium`, `ducange`, `e-ndp`, `e-rara`, `formulae-open`, `freem`, `geste`, `gregobase`, `hab-edoc`, `hrcak-marulana`, `htromance-french`, `htromance-italian`, `htromance-latin`, `htromance-spain`, `josephus-latin`, `koenigsfelden`, `littre`, `llct1`, `lo-congres`, `mazarinades`, `mcvf-ppchf`, `meloniromance`, `memis`, `nb-no`, `noscemus`, `openmgh`, `osta`, `pleias-french-books`, `saenkoromance`, `salom`, `sdhk`, `socinian-letters`, `theatre-classique`, `transcriboquest-2025`, `typikon-bible`, `ud`, `wellcome`, `wiktionary-ca`, `wiktionary-eu`, `wiktionary-frm`, `wiktionary-fro`, `wiktionary-oc`, `wiktionary-osp`, `wiktionary-pro`
**Members** (67): `alim`, `analecta-hymnica`, `aranese`, `bdcamoes`, `bfm`, `biblia-medieval`, `bim-sahcoba`, `cantigas`, `cantus`, `capitularia`, `castilian-htr`, `cometa`, `comma`, `corpus-corporum`, `corpus-thomisticum`, `cremma-medieval`, `croala`, `ctilc`, `cv-sardinian`, `derom`, `digiliblt`, `digiliblt-tei`, `disco`, `divinum-officium`, `ducange`, `e-ndp`, `e-rara`, `formulae-open`, `freem`, `geste`, `gregobase`, `hab-edoc`, `hrcak-marulana`, `htromance-french`, `htromance-italian`, `htromance-latin`, `htromance-spain`, `josephus-latin`, `koenigsfelden`, `littre`, `llct1`, `lo-congres`, `mazarinades`, `mcvf-ppchf`, `meloniromance`, `memis`, `nb-no`, `noscemus`, `openmgh`, `osta`, `pleias-french-books`, `saenkoromance`, `salom`, `sdhk`, `socinian-letters`, `theatre-classique`, `transcriboquest-2025`, `typikon-bible`, `ud`, `wellcome`, `wiktionary-ca`, `wiktionary-eu`, `wiktionary-frm`, `wiktionary-fro`, `wiktionary-oc`, `wiktionary-osp`, `wiktionary-pro`
**Members** (70): `alim`, `analecta-hymnica`, `aranese`, `bdcamoes`, `bfm`, `biblia-medieval`, `bim-sahcoba`, `cantigas`, `cantus`, `castilian-htr`, `cometa`, `comma`, `corpus-corporum`, `corpus-thomisticum`, `cremma-medieval`, `cremma-medii-aevi`, `croala`, `ctilc`, `cv-sardinian`, `derom`, `digiliblt`, `digiliblt-tei`, `disco`, `divinum-officium`, `ducange`, `e-ndp`, `e-rara`, `formulae-open`, `freem`, `gallicorpora-incunabula`, `gallicorpora-manuscripts`, `geste`, `gregobase`, `hab-edoc`, `hrcak-marulana`, `htromance-french`, `htromance-italian`, `htromance-latin`, `htromance-spain`, `iforal`, `josephus-latin`, `koenigsfelden`, `littre`, `llct1`, `lo-congres`, `mazarinades`, `mcvf-ppchf`, `meloniromance`, `memis`, `nb-no`, `noscemus`, `openmgh`, `osta`, `pleias-french-books`, `saenkoromance`, `salom`, `sdhk`, `socinian-letters`, `theatre-classique`, `transcriboquest-2025`, `typikon-bible`, `ud`, `wellcome`, `wiktionary-ca`, `wiktionary-eu`, `wiktionary-frm`, `wiktionary-fro`, `wiktionary-oc`, `wiktionary-osp`, `wiktionary-pro`

### epigraphy

> The Papyrologist-Epigraphist — reads what survives on stone, sherd, papyrus and tablet, lacunae and all.

Documentary corpora at the artifact grain: papyri, the Latin/Greek and Levantine and Sicilian inscription databases, the Continental Celtic, Italic and Tyrsenian editions, ogham stones, Hittite tablets — the shelves where fragment search and findspots earn their keep.

**Members** (63): `aio`, `armepic`, `ashli`, `calfa-inscriptions`, `ceipom`, `ceipp-rongorongo`, `damos`, `dharma-campa`, `dharma-deccan`, `dharma-khmer`, `dharma-nusantara`, `dharma-pyu`, `dharma-tamil`, `dio-epidoc`, `ecg`, `edb`, `edcs`, `edh`, `edr`, `elephantine`, `etrulab`, `extrabiblical`, `ig-cyprus`, `iip`, `ircyr`, `irt`, `isicily`, `itant`, `kyprianos`, `latinnow`, `lexlep`, `lexlep-words`, `linear-a-accounting`, `memis`, `meroitic-griffith`, `nabu-places`, `neopunic-jongeling`, `nrich-geumseokmun`, `obi-burmese`, `ociana`, `ogham`, `open-etruscan`, `papygreek`, `papyri-ddbdp`, `papyri-wl`, `paramara`, `pathyris-topography`, `pgp-geniza`, `pleiades`, `riig`, `rundata`, `runesdb`, `siddham`, `sigla`, `sii-clean`, `tir`, `tlhdig`, `trismegistos`, `trismegistos-geo`, `ucd`, `usep`, `wiktionary-phn`, `wiktionary-xpu`

### slavic

> The Slavicist — Cyril and Methodius to the damaskini, canon to vernacular.

Old Church Slavonic and its daughters: the OCS/Old Russian treebanks, the gospel and monument corpora, Freising, the Slovenian historical lane with PriLit's earliest narrative prose (1643–1866), Balkan damaskini, and the Church Slavonic dictionary shelves.

**Members** (52): `archiv-slav-phil`, `bg-wikisource`, `birchbark`, `ccmh`, `comenius`, `cs-wikisource`, `damaskini`, `elektire`, `elizabeth-bible`, `eltec-srp`, `freising`, `gams-zrcalo`, `goo300k`, `hr-wikisource`, `hrcak-marulana`, `imp`, `kdsp`, `korba`, `korpus16`, `litopys`, `mdz-protestant`, `mk-wikisource`, `old-serbian-diac`, `pl-wikisource`, `ponomar`, `prague-bible-1488`, `prilit`, `proiel`, `pvl-collation`, `ru-wikisource`, `scat`, `scripta-bulgarica`, `senie`, `sl-lexica`, `sl-wikisource`, `slavistics-pd`, `slouniki-nasovic`, `sr-wikisource`, `torot`, `typikon-bible`, `ud`, `uk-wikisource`, `vuk-danicic`, `wiktionary-cu`, `wiktionary-orv`, `wiktionary-pox`, `wiktionary-sh`, `wiktionary-zle-ort`, `wiktionary-zlw-ocs`, `wiktionary-zlw-opl`, `wiktionary-zlw-osk`, `wiktionary-zlw-slv`

### germanic

> The Germanicist — Gothic and Old English to the Norse sagas and the runestones, the word-hoard of all three branches.

All three branches, oldest layer to the print era. Gothic: the Wulfila Bible lemmatized, beside the proiel/ud treebanks. English: Old English verse and prose parsed (ASPR, YCOE, YCOEP, ISWOC) with Bosworth-Toller and Beowulf in Klaeber's edition (perseus-anglit); Middle English (CME, PCMEP, the MED headword list); early modern English at scale (EEBO-TCP, ECCO-TCP, Evans-TCP, PCEEC2's letters, EMMO's manuscripts, LEME's lexicons, the Stationers' Register, the Statutes of the Realm, British Library and Wellcome books). Continental West Germanic: Old High German and Old Saxon (ReA, the Heliand in HeliPaD), Middle High German (ReM), Early New High German (ReF, IPCHG), Middle Low German and Low Rhenish (ReN), the German print era (DTA, the Wolfenbüttel editions, the Deutsche Inschriften), Old Dutch, Early Middle Dutch and Old Frisian (the INT corpora), Dutch literature and newspapers (DBNL, Delpher), historical Yiddish (PPCHY). North Germanic: Old Icelandic sagas and manuscripts (IcePaHC, the Saga Corpus, Menota, the OICEN transcriptions) with Cleasby-Vigfusson and Zoëga, Faroese (FarPaHC), Old Norwegian and the Poetic Edda (Menotec), Old and early modern Swedish (Fornsvenska, Söderwall and Schlyter, Språkbanken's early modern Swedish corpora, the SDHK charters), Danish and Norwegian literature (ADL, Kierkegaard, Ibsen, MeMo, the Norwegian National Library), and the runic inscriptions (Rundata, RuneS, dual-tagged epigraphy). The Wiktionary historical-language shelves (Gothic, Old Norse, Old Swedish, Old Frisian, Middle Dutch, Middle English, Middle High German, Scots) round it out.

**Members** (82): `adl`, `aspr`, `blbooks`, `bokselskap`, `bosworth-toller`, `clark-hall`, `cleasby-vigfusson`, `cme`, `corpus-gysseling`, `corpus-oudfries`, `corpus-oudnederlands`, `dbnl`, `delpher-newspapers`, `dio-epidoc`, `doec`, `dta`, `ecco-tcp`, `eebo-tcp`, `emmo`, `evans-tcp`, `farpahc`, `fornsvenska`, `fritzner`, `fsv-lexica`, `grand-tour`, `hab-edoc`, `helipad`, `helsinki`, `ibsen-skrifter`, `icepahc`, `ipchg`, `iswoc`, `kalkar`, `koenigsfelden`, `leme`, `lnb-newspapers`, `luebben-walther`, `mayhew-skeat`, `med-headwords`, `memo`, `menota`, `menotec`, `mhdbdb`, `nb-no`, `nysvenska`, `oedt`, `oic-htr`, `pceec2`, `pcmep`, `perseus-anglit`, `ppchy`, `proiel`, `rea`, `ref`, `rem`, `ren`, `rundata`, `runesdb`, `saga-corpus`, `sdhk`, `sks`, `stationers-register`, `statutes-realm`, `transcriboquest-2025`, `ud`, `wellcome`, `wiktionary-ang`, `wiktionary-dum`, `wiktionary-enm`, `wiktionary-gmh`, `wiktionary-gmq-osw`, `wiktionary-goh`, `wiktionary-got`, `wiktionary-non`, `wiktionary-odt`, `wiktionary-ofs`, `wiktionary-osx`, `wiktionary-sco`, `wulfila`, `ycoe`, `ycoep`, `zoega`

### celtic

> The Celticist — from Lepontic stones to the Old Irish glossators.

Continental Celtic epigraphy (RIIG, Lexicon Leponticum and its word shelf), ogham Primitive Irish, CorPH's Early Irish, the St Gall Priscian glosses in Latin and Old Irish, the UD Old Irish treebanks, the kaikki attested-Celtic extracts riding wiktionary-recon, and the GPC open subset as the Welsh dictionary shelf.

**Members** (31): `br-wikisource`, `celt`, `corph`, `cy-wikisource`, `early-irish-glossaries`, `en-wikisource-macbain`, `fr-wikisource-catholicon`, `gpc`, `gutorglyn`, `kw-wikisource`, `lexlep`, `lexlep-words`, `llyfr-ancr`, `manx-texts`, `ogham`, `pomic`, `rhyddiaith`, `riig`, `stgall-priscian`, `transcriboquest-2025`, `ud`, `wiktionary-br`, `wiktionary-cel-bry-pro`, `wiktionary-cel-pro`, `wiktionary-cy`, `wiktionary-ga`, `wiktionary-gd`, `wiktionary-gv`, `wiktionary-kw`, `wiktionary-recon`, `wurzburg-glosses`

### italic

> The Italicist — the languages of pre-Roman Italy, Oscan to Etruscan to Raetic.

The Sabellic, Etruscan, Venetic and Raetic epigraphic shelves (CEIPoM, ItAnt, the Etruscan editions, TIR), Lepontic at the Celtic border, I.Sicily's island mix, and the Sabellic-to-Latin loan lane.

**Members** (14): `burman-concordance`, `ceipom`, `etruscan-loans`, `isicily`, `itant`, `larth-etp`, `lexicon-itant`, `lexlep`, `lexlep-words`, `open-etruscan`, `sabellic-loans`, `tir`, `ud`, `wiktionary-recon`

### etym

> The Comparative Indo-Europeanist — laryngeals, reflex chains, the long descent of words.

The reconstruction shelves: the kaikki proto-extracts, IE-CoR cognacy, LIV, the Leiden Latin dictionary, StarLing's bases, and the curated loan edges. Non-IE lanes of the same shelves ride their own axes too — dual-tagging, never folding.

**Members** (84): `acd`, `calfa-lexicon`, `cldf-spine`, `clics`, `csd`, `derom`, `dyenindoeuropean`, `edl`, `etruscan-loans`, `iecor`, `kaufman-pmed`, `kitchensemitic`, `kytexts`, `leeainu`, `liv`, `mcd`, `meloniromance`, `nabu-lects`, `nivkh-corpus`, `northperulex`, `peirosst`, `robbeetstriangulation`, `sabellic-loans`, `saenkoromance`, `sagartst`, `savelyevturkic`, `shorto-mkcd`, `starling`, `tlopo`, `uralex`, `westoldturkic`, `wiktextract`, `wiktionary-ain`, `wiktionary-arn`, `wiktionary-bnt-pro`, `wiktionary-bsk`, `wiktionary-cel-bry-pro`, `wiktionary-cel-pro`, `wiktionary-ckt`, `wiktionary-eu`, `wiktionary-euq-pro`, `wiktionary-hai`, `wiktionary-hu`, `wiktionary-ira-pro`, `wiktionary-itl`, `wiktionary-jpx-pro`, `wiktionary-jpx-ryu-pro`, `wiktionary-ket`, `wiktionary-koi`, `wiktionary-kpv`, `wiktionary-mdf`, `wiktionary-mhr`, `wiktionary-mns-cen`, `wiktionary-mns-nor`, `wiktionary-mrj`, `wiktionary-myv`, `wiktionary-nio`, `wiktionary-niv`, `wiktionary-poz-pro`, `wiktionary-qfa-yen-pro`, `wiktionary-recon`, `wiktionary-se`, `wiktionary-sit-pro`, `wiktionary-sjd`, `wiktionary-sje`, `wiktionary-sju`, `wiktionary-sma`, `wiktionary-smi-pro`, `wiktionary-smj`, `wiktionary-smn`, `wiktionary-sms`, `wiktionary-syd-pro`, `wiktionary-trk-pro`, `wiktionary-udm`, `wiktionary-urj-fin-pro`, `wiktionary-urj-prm-pro`, `wiktionary-urj-pro`, `wiktionary-xpm`, `wiktionary-ykg`, `wiktionary-yrk-tun`, `wiktionary-yux`, `wiktionary-zko`, `wold`, `zhangrgyalrong`

### biblical

> The Biblical scholar — one text across Hebrew, Greek, Latin, Syriac, Coptic and English witnesses.

The cross-language scripture hat: the Masoretic shelves and the Scrolls, the Greek NT, Vulgate and WEB, Peshitta and the Syriac corpus, Coptic Scriptorium, the Targums, and the OSHB-BHSA bridging module. The hebrew and syriac language desks coexist with this hat by design.

**Members** (48): `abbott-smith`, `arak29-bible`, `bdb-aramaic`, `bdb-full`, `betamasaheft-works`, `bhsa`, `biblia-medieval`, `bridging`, `cntr`, `coptic-scriptorium`, `dss`, `dtucph-sp`, `ebible-pacific`, `elizabeth-bible`, `eng-web`, `erzya-nt-1821`, `etcbc-syriac`, `etcbc-syrnt`, `etcbc-targum`, `extrabiblical`, `hebrew-lexicon`, `hexapla`, `igntp`, `levita-animadversions`, `macula-greek`, `mam`, `ntvmr`, `ocp`, `opengnt`, `oshb`, `peshitta`, `rp-byzantine`, `sblgnt`, `sdbh`, `sefaria`, `sefer-hashorashim`, `sheneset`, `stepbible-lexicons`, `stepbible-tagnt`, `stepbible-tahot`, `syriac-corpus`, `syriac-htr-gt`, `theot`, `tischendorf`, `typikon-bible`, `ud`, `vulgate`, `wulfila`

### hebrew

> The Hebraist — Masoretic vowels, Qumran consonants, the Aramaic of the Targums.

The Hebrew-and-Aramaic language desk beside the cross-language biblical hat: OSHB, BHSA, DSS, SDBH and the lexicon shelf, the Sefaria Targums, the bridging crosswalk, and IIP's inscriptions of Israel/Palestine.

**Members** (34): `bdb-aramaic`, `bdb-full`, `ben-yehuda`, `ben-yehuda-dictionary`, `bhsa`, `bridging`, `dicta-bavli`, `dicta-library`, `digital-mishnah`, `digital-mishnah-tosefta`, `dss`, `dtucph-sp`, `elephantine`, `etcbc-targum`, `extrabiblical`, `hebrew-lexicon`, `hexapla`, `iip`, `jastrow`, `klein`, `krupnik`, `levita-animadversions`, `mam`, `oshb`, `pgp-geniza`, `sdbh`, `sefaria`, `sefaria-lexicons`, `sefer-hashorashim`, `stepbible-lexicons`, `stepbible-tahot`, `ud`, `wiktionary-arc`, `wiktionary-myz`

### syriac

> The Syriacist — the Peshitta and the estrangela bookshelf.

The Syriac language desk: the ETCBC Peshitta and the Digital Syriac Corpus, riding beside the biblical hat by design.

**Members** (10): `bl-syriac-manuscripts`, `etcbc-syriac`, `etcbc-syrnt`, `hmml-reading-room`, `peshitta`, `sedra`, `syriac-corpus`, `syriac-htr-gt`, `syriaca`, `wiktionary-syc`

### ethiopic

> The Ethiopicist — Aksum to the scriptoria: Enoch, Jubilees, and the Geʿez Bible.

The Ethiopic (Gǝʿǝz) desk in the Oriental-Christian neighborhood: the Beta maṣāḥǝft transcriptions (the Geʿez Bible, 1 Enoch, Jubilees, the Kebra nagast, royal chronicles), Dillmann's Lexicon, and the TraCES analyzed corpus with its Aksumite inscriptions — riding beside the biblical hat by design.

**Members** (8): `betamasaheft-manuscripts`, `betamasaheft-works`, `dillmann`, `hmml-reading-room`, `theot`, `traces`, `wiktionary-gez`, `wiktionary-xsa`

### arabic

> The Arabist — the Islamicate library whole, Quran and hadith to falsafa and adab.

The OpenITI lane: premodern Arabic and Persian literature at corpus scale — Quran and hadith, history and biography, law and falsafa, the dīwāns and adab — with the Persian shelf (Ḥāfiẓ, Ibn Sīnā) riding the same Arabic-script fold that makes ara/fas cross-searchable — and DiCCAS, disaster accounts excerpted from ten classical sources with catastrophe terminology tagged — and the KITAB text-reuse instrument: upstream-computed reuse edges joining the held OpenITI books pairwise on the intertext desk.

**Members** (18): `althurayya`, `corpus-coranicum`, `corpus-coranicum-manuscripts`, `corpus-coranicum-variants`, `diccas`, `glossga`, `hawramani-lexicon`, `kitab`, `kitab-reuse`, `lane-lexicon`, `makhzan`, `ociana`, `openiti`, `ottoman-ocr`, `pgp-geniza`, `quranic-corpus`, `tanzil`, `wiktionary-ar`

### hittite

> The Hittitologist — Anatolia in cuneiform, KBo and KUB by tablet and line.

The Hittite desk: TLHdig's tablet corpus (dual-tagged cuneiform by ruling — its lines also carry Akkadian, Sumerian, Luwian, Hattic, Hurrian), the glossed Hittite texts, the UD Hittite treebank, and ACLT's Hieroglyphic Luwian inscriptions.

**Members** (7): `aclt`, `hittite-glossed`, `tlhdig`, `ud`, `wiktionary-hit`, `wiktionary-xlc`, `wiktionary-xlu`

### cuneiform

> The Assyriologist — Sumerian, Akkadian, Ugaritic, Hittite: the tablet world entire.

The cuneiform-culture shelves: Oracc and CDLI, ETCSL's Sumerian literature, eBL's fragments, the Copenhagen Ugaritic Corpus (alphabetic cuneiform), and TLHdig shared with the Hittitologist.

**Members** (18): `achemenet`, `cdli`, `cigs`, `cuc`, `ebl`, `edubba-overlay`, `etcsl`, `mtaac`, `oracc`, `osl`, `pna`, `rsti`, `seal`, `tlhdig`, `ud`, `wiktionary-akk`, `wiktionary-hit`, `wiktionary-sux`

### egyptian

> The Egyptologist — hieroglyphs to Coptic, one language across four millennia of script.

The Egyptian-Coptic continuum: the TLA corpora and word list (tla-hf, aes, aed), the Coptic lexicon with its egy-cop crosswalk, and Coptic Scriptorium.

**Members** (18): `aed`, `aes`, `ccl`, `coptic-scriptorium`, `drat`, `edubba-overlay`, `elephantine`, `jsesh-signs`, `kyprianos`, `marcion-crum`, `meroitic-griffith`, `paths-colophons`, `pathyris-topography`, `pnm`, `sheneset`, `tla-hf`, `ud`, `unikemet`

### iranian

> The Iranologist — the Avesta to the Achaemenid inscriptions, Old Iranian liturgy toward Middle Persian.

The Iranian-language lane, Zoroastrian canon at its heart: the TITUS Avesta (Old Iranian liturgy — grant-gated private research, not a public holding) and the Old Persian of the Achaemenid royal inscriptions, which ride the ORACC and CDLI cuneiform shelves whole — their trilinguals' Old Persian column the desk's shared lane with the tablet world — classical Persian literature (Hafez's Divan with its aligned English, perseus-farsilit) — and the Middle Iranian east: Skjærvø's British Library Khotanese editions, the Invisible East catalog's Khotanese/Sogdian/Bactrian/Judeo-Persian documents, and the trilingual ŠKZ inscription with its Parthian and Middle Persian columns.

**Members** (19): `bartholomae`, `cab-corpus`, `cab-manuscripts`, `cdli`, `ganjoor`, `iedc`, `openampd`, `oracc`, `parsipy-stems`, `perseus-farsilit`, `shkz`, `skjaervo-khotanese`, `wiktionary-fa`, `wiktionary-ira-pro`, `wiktionary-kho`, `wiktionary-peo`, `wiktionary-sog`, `wiktionary-xbc`, `wiktionary-xpr`

### indic

> The Indologist — Veda to sastra, the Sanskrit library and its instruments.

The Sanskrit, Prakrit and Pali lane: GRETIL and SARIT, the DCS treebank, Monier-Williams, the Vedic UD treebank, and SuttaCentral's canon.

**Members** (53): `ambuda`, `ap90`, `bhsd`, `dacon`, `dcs`, `dharma-deccan`, `dharma-mdt`, `dharma-tamil`, `dpd`, `dsbc`, `gra`, `gretil`, `gretil-legacy`, `gretil-lemmas`, `gu-wikisource`, `kannada-texts`, `madurai`, `mahan-kosh`, `mitra-parallel`, `mw`, `nabu-data`, `osbct`, `pali-canon-lemmas`, `paramara`, `polyglotta-tlb`, `prakrit-lexicons`, `prakrit-texts`, `pts-ped`, `pw`, `pwg`, `sarit`, `shabados`, `siddham`, `sii-clean`, `skd`, `suttacentral`, `tamilex`, `te-wikisource`, `tipitaka-lk`, `ud`, `vcp`, `vedaweb`, `vedic-prose-corpus`, `wiktionary-dv`, `wiktionary-kn`, `wiktionary-ml`, `wiktionary-pa`, `wiktionary-pi`, `wiktionary-pra`, `wiktionary-sa`, `wiktionary-si`, `wiktionary-ta`, `wiktionary-te`

### buddhist

> The Buddhologist — the dharma across the Pali, Sanskrit, Chinese and Tibetan canons.

Cross-cutting by design: SuttaCentral, CBETA, SARIT, and GRETIL whole — membership is whole-source, so GRETIL rides here although only part of its shelf is Buddhist — and the Derge Kangyur and Tengyur: the fourth canon leg.

**Members** (22): `bdrc-transcriptions`, `bhsd`, `cbeta`, `derge-kangyur`, `derge-tengyur`, `dpd`, `dsbc`, `e84000`, `gretil`, `late-han-transcriptions`, `lotsawa-house`, `mitra-parallel`, `mvp`, `osbct`, `pali-canon-lemmas`, `polyglotta-tlb`, `ptg`, `pts-ped`, `rkts-kanjur`, `sarit`, `suttacentral`, `tipitaka-lk`

### tibetan

> The Tibetologist — the Land of Snows from Dunhuang documents to the complete Derge canon.

The Tibetan desk opens with the canon whole: the Public-Domain Digital Derge Kangyur and Tengyur (Esukhia's exact-representation of the woodblocks, Toh numbers as the crosswalk key), 84000's English translation layer, OTDO's Old Tibetan documents, and the gold-annotation lane (SOAS POS, the Annals and Chronicle); the lexicon shelves join as their packets land.

**Members** (21): `actib`, `bdrc-transcriptions`, `bialek-annals`, `classical-tibetan`, `derge-kangyur`, `derge-tengyur`, `e84000`, `hill-verb-stems`, `jaschke-1881`, `lotsawa-house`, `mitra-parallel`, `monlam-lexicon`, `mvp`, `nabu-data`, `old-tibetan`, `otdo`, `polyglotta-tlb`, `rkts-kanjur`, `soas-tibetan`, `tibetan-verbs`, `wiktionary-bo`

### korean

> The Koreanist — the hanmun state record and the first hangul vernacular.

The Korean desk opens on the dynastic record itself: the Veritable Records of Joseon (sillok) in the original hanmun via NIKH's open XML dumps, joined by the Goryeosa family on the same DTD (the pre-Joseon dynastic history, its chronological digest, and the state council's daily register), with the Seungjeongwon ilgi and the ITKC classics to follow, and the Middle Korean Wikisource shelf as the vernacular leg. The OKHC historical slice widens the desk beyond the state record: the Samguk sagi (the oldest Korean history), the Ilseongnok, the ITKC munjip mass, and the AKS/Kyujanggak/NHM old-literature shelves, each record carrying its own PD-vs-nc label.

**Members** (13): `bibyeonsa`, `goryeosa`, `goryeosa-jeoryo`, `itkc`, `itkc-catalog`, `ko-wikisource-mk`, `nrich-geumseokmun`, `okhc`, `robbeetstriangulation`, `sillok`, `sjw`, `wiktionary-ko`, `wiktionary-okm`

### sea

> The Southeast Asianist — the Indic cosmopolis at its eastern edge: Sanskrit charters beside the vernaculars they seeded.

Epigraphy-first, opening on the DHARMA corpora: the Old Khmer inscriptions (the Cœdès K-numbers), the Campā corpus, the Nusantara charters (Old Malay, Old Javanese, Old Sundanese), the Pyu corpus, and the Bagan Old Burmese inscriptions — with the kakawin critical editions as the literary wing and the Old Javanese Wordnet as its glossary, joining as their packets land.

**Members** (17): `ban-wikisource`, `dharma-campa`, `dharma-javanese-texts`, `dharma-khmer`, `dharma-nusantara`, `dharma-pyu`, `jenner-khmer`, `jv-wikisource`, `ms-wikisource`, `my-wikisource`, `obi-burmese`, `ojw`, `shorto-mkcd`, `su-wikisource`, `th-wikisource`, `wiktionary-okz`, `wiktionary-poz-pro`

### sinitic

> The Sinologist — the classical Chinese written world and its phonological deep past.

Literary and classical Chinese with its reconstruction instruments: Kanripo and CBETA, TLS, Baxter-Sagart and the Qieyun-system database, Unihan, the Heian hanzi dictionaries, the UD lzh treebanks, SuttaCentral's Agamas, the kaikki zh extract riding wiktionary-recon — the Đại Việt classical shelf (the sinographic cosmopolis reaching Vietnam, as sillok reaches Korea) — and the desk's instruments: the CHGIS historical gazetteer (TGAZ placenames, 221 BCE–1911) and the CBDB prosopography artifact (~658k persons, held for the persons-layer ruling).

**Members** (36): `babelstone-ids`, `baley-manuscripts`, `baxter-sagart`, `cbdb`, `cbeta`, `chgis`, `classical-modern`, `hdic`, `kanripo`, `kr-gaiji`, `late-han-transcriptions`, `lzh-collection`, `menggu-ziyun`, `mitra-parallel`, `obimd`, `peirosst`, `polyglotta-tlb`, `qieyun-restored`, `sagartst`, `shuowen`, `suttacentral`, `tianyige`, `tls`, `tshet-uinh`, `ud`, `unihan`, `viet-wikisource`, `wenhai`, `wiktionary-recon`, `wiktionary-sit-pro`, `wiktionary-tyz`, `wiktionary-vi`, `wiktionary-za`, `zh-wikisource`, `zhangrgyalrong`, `zhongyuan`

### japonic

> The Japanologist — Old Japanese song to the Sino-Japanese dictionary tradition.

The Japanese lane, premodern-first: Genji in Ikeda's critical edition at manuscript-line grain, the Kokinshū and two Man'yōshū witnesses in NIJL's TEI, the みんなで翻刻 crowd-transcription mass, and the NRCT historical gazetteer — beside the ONCOJ corpus and lexicon, EDRDG's dictionaries, HDIC and Unihan shared with the Sinologist, and the kaikki ojp extract riding wiktionary-recon.

**Members** (24): `aozora`, `edrdg`, `engishiki`, `hachidaishu`, `haga-jinmei`, `hdic`, `honkoku`, `ja-wikisource`, `kokubunken`, `kouigenji`, `kradfile`, `ndl-kotenseki`, `ninjal-textdb`, `nrct`, `okinawa-go-jiten`, `oncoj`, `oncoj-lexicon`, `robbeetstriangulation`, `ud`, `unihan`, `wiktionary-ain`, `wiktionary-jpx-pro`, `wiktionary-jpx-ryu-pro`, `wiktionary-recon`

### turkic

> The Turkologist — the runiform steppe to the Chagatai chancery, one literary continuum.

The Turkic historical lane, opening on ATMO's Jarring-collection Turki manuscripts (line-by-line TEI, Perso-Arabic with transliteration) and the kaikki Old Turkic / Old Uyghur / Chagatai extracts — the Wilkens Old Uyghur dictionary and the runiform inscriptions joining as their packets and asks land.

**Members** (15): `atmo`, `belgu`, `makhzan`, `ottoman-ocr`, `robbeetstriangulation`, `savelyevturkic`, `tr-wikisource`, `turkic-pd`, `ud`, `westoldturkic`, `wiktionary-ota`, `wiktionary-recon`, `wiktionary-trk-oat`, `wiktionary-trk-pro`, `wilkens-oui`

### mongolic

> The Mongolist — the Secret History's empire in its own words, hanzi transcription beside romanization.

The Mongolic-Tungusic lane, opening on Street's romanized Secret History via Monumenta Altaica (use granted by the site's maintainer, 2026-09-27) — the kaikki Manchu extract, the zh.wikisource hanzi transmission text and the Manchu corpus asks joining as they land.

**Members** (9): `altaica-shm`, `manroto`, `mnc-wikisource`, `mongolic-pd`, `ptg`, `robbeetstriangulation`, `shiratori-shm`, `wiktionary-recon`, `wiktionary-xng`

### americas

> The Americanist — the colonial record of the indigenous Americas, Zapotec testaments to the Andean chronicle.

The indigenous-Americas lane, colonial-era first: Ticha's Valley Zapotec TEI (Córdova's 1578 Arte, Agüero's 1666 Miscelaneo, the testaments and their period Spanish translations), the Royal Danish Library's Guaman Poma Nueva corónica (Spanish with Quechua and Aymara passages), and the UD Tupinambá and Old Guaraní treebanks of the Jesuit grammars and catechisms — the modern UD treebanks of American languages deliberately out.

**Members** (12): `brinton`, `guaman-poma`, `kaufman-pmed`, `langas`, `northperulex`, `popolwuj`, `ticha`, `ud`, `wiktionary-arn`, `wiktionary-hai`, `wiktionary-nci`, `wiktionary-tpw`

### africa

> The Africanist — Ajami manuscripts beyond the Nile–Ethiopia axis, Hausa praise poems to Wolof Murid verse.

Africa beyond the Egyptian and Ethiopic desks: the NEH Ajami collection's Hausa, Mandinka, Fula and Wolof manuscripts in romanized transcription, the public-domain reference shelf in archive.org's uncorrected OCR — Griffith's Old Nubian texts, the Swahili of Steere, Taylor, Büttner and Velten, Schön's and Robinson's Hausa, Hanoteau's Tuareg grammar and Kabyle poetry, Koelle's Vai — and the Old Nubian UD treebank, the medieval Nile kingdoms' language parsed word by word.

**Members** (4): `africa-pd`, `bu-ajami`, `old-nubian-ud`, `wiktionary-bnt-pro`

### baltic

> The Balticist — the Lutheran-print littoral, Mancelius' Latvian to Agricola's Finnish.

The early vernaculars of the eastern Baltic shore, where the Reformation and the Counter-Reformation first put Baltic and Finnic languages into print: SENIE's Old Latvian (1507–1800 — the catechisms, Mancelius, Glück's Bible, the manuscript dictionaries), with the Old Literary Finnish and the Old Lithuanian, Old Prussian and Old Estonian shelves joining as their packets land.

**Members** (18): `agricola`, `digar-corpora`, `erab`, `giellalt-dicts`, `liv4ever`, `senie`, `skvr`, `vakk`, `vks`, `vnsk`, `wiktionary-et`, `wiktionary-izh`, `wiktionary-krl`, `wiktionary-lud`, `wiktionary-olo`, `wiktionary-vep`, `wiktionary-vot`, `wiktionary-vro`

### uralic

> The Uralicist — the Old Hungarian codices and Agricola's Finnish to the Samoyed field notebooks, one family across nine branches.

The Uralic family whole, Finnic and Saami to Hungarian, Mordvin, Permic, Ob-Ugric and Samoyedic. It opens on the held Finnic shelves (VKS's Old Literary Finnish of 1543–1810, VAKK's Old Written Estonian, the Estonian books of DIGAR in uncorrected OCR, the Estonian Wiktionary) and the comparative layer (UraLex's basic-vocabulary cognate sets; the Proto-Uralic, Proto-Finnic and Proto-Saami Wiktionary shelves; the West Old Turkic loans into Hungarian). The Old Hungarian codices, the Finnic folk poetry, the small Finnic languages, the Saami, Mordvin, Permic, Mari, Ob-Ugric and Samoyedic corpora and the Uralic treebanks join as their packets land. Where a language has little written history, modern fieldwork documentation is in scope, its recording period stated.

**Members** (55): `agricola`, `digar-corpora`, `erab`, `erzya-nt-1821`, `giellalt-corpus`, `giellalt-dicts`, `hgds`, `inel-enets`, `inel-kamas`, `inel-nenets`, `inel-nganasan`, `inel-selkup`, `liv4ever`, `mordvin-folk-poetry`, `nytud-uralic`, `omagyar`, `paasonen-mw`, `skvr`, `ud`, `uralex`, `vakk`, `vks`, `vnsk`, `westoldturkic`, `wiktionary-et`, `wiktionary-hu`, `wiktionary-izh`, `wiktionary-koi`, `wiktionary-kpv`, `wiktionary-krl`, `wiktionary-lud`, `wiktionary-mdf`, `wiktionary-mhr`, `wiktionary-mns-cen`, `wiktionary-mns-nor`, `wiktionary-mrj`, `wiktionary-myv`, `wiktionary-nio`, `wiktionary-olo`, `wiktionary-se`, `wiktionary-sjd`, `wiktionary-sje`, `wiktionary-sju`, `wiktionary-sma`, `wiktionary-smi-pro`, `wiktionary-smj`, `wiktionary-smn`, `wiktionary-sms`, `wiktionary-udm`, `wiktionary-urj-fin-pro`, `wiktionary-urj-pro`, `wiktionary-vep`, `wiktionary-vot`, `wiktionary-vro`, `wiktionary-yrk-tun`

### pacific

> The Pacific philologist — the Polynesian languages in their first prints, the Māori press to the mission Bibles.

The languages of the Pacific in their own historical texts, opening on the Niupepa collection: the Māori-language newspapers of 1842–1932 at the page grain, with the island print shelves joining as their packets land.

**Members** (4): `ceipp-rongorongo`, `ebible-pacific`, `niupepa`, `wiktionary-poz-pro`

### local

> The Librarian — the owner's own shelves: dossiers, library, notes, and the sources' own records.

The canonical-memory shelves (architecture §16): local-language, local-lemmas, local-library, local-notes, local-source.

**Members** (5): `local-language`, `local-lemmas`, `local-library`, `local-notes`, `local-source`

## Working the axes — the commands

The shipped surfaces read the registry. Each takes an axis by name; axis
names never collide with source slugs, so a bare name resolves unambiguously
to a desk. They come in three families: the **grouped views** (`list`/`status
--axis`), which regroup a flat table under the desks; the **membership
filter** (`search`/`export --axis`), which scopes a query to a desk's shelves;
and the **desk card** (`nabu axis`), the reference page for one desk.

- **`nabu enable <axis>`** (and `enable <source>`) — the first-time step:
  adds the desk's members (or one source) to `local/config/profile.yml`, this
  box's enablement config (P44-r3b). Enablement governs what `sync` /
  `sync --all` acquires and the default row set of `list`/`status`/
  `health`; `search`/`show`/`export` always see everything held. A desk is
  workable only after `enable <axis>` → `sync <axis>` — every desk page
  teaches the quartet in that order.

- **`nabu list --axis`** — the shelf census grouped under the desks. Bare
  `--axis` renders every desk in the ratified order; `--axis slavic` renders
  one; `--axis slavic,celtic` renders those, in the order named. Each desk
  leads with its persona line, then its member rows indented beneath. A
  source appears under every desk it serves (stated once). An unknown axis
  name is refused with the known set listed; the plain ungrouped census is
  unchanged.

- **`nabu status --axis`** — the same grouping over the status table
  (enablement, last sync, drift). Same bare / one / comma-list forms, same
  ratified order, same appears-under-each-desk rule.

- **`nabu sync <axis>`** and **`nabu sync --axis a,b`** — sync a desk's
  members. A bare positional name resolves **exact slug first, then axis**:
  a real slug syncs that one source, and a name that is not a slug but is a
  desk expands to that desk's members. `--axis a,b` selects several desks
  and prints one group each, in order. Expansion is pure per-source fan-out:
  each member syncs exactly as `sync <slug>` would, its report line
  byte-unchanged, under a one-line axis header.

  **The asymmetry to know:** an axis expansion is *not* an explicit
  per-source request, so **unwired members are skipped** — reported by name
  on one `skipped (unwired): …` line, never silently. Feature modules
  follow the same rule: since the 2026-08-18 semantics ruling `wired` is
  a channel-verification fact for every kind, so a wired module (every
  module in the registry as of October 2026) syncs with its desk like any
  member, and an unwired one is skipped under its own honest label,
  `skipped (module — sync directly): …`. An explicit
  `sync <unwired-slug>` syncs that source anyway, with a note. The desk is
  a convenience over the wired shelf; the slug is a direct order.

- **`nabu search --axis NAME[,NAME…]`** and **`nabu export --axis`** — the
  membership *filter*: the named desks expand to the union of their member
  slugs and the query is scoped to those shelves — `slug IN (…)`, the
  multi-source generalization of `--source SLUG`. It composes with every
  search path (text, `--lemma`, `--fuzzy`, `--near`) and every other filter,
  and AND-composes with a single `--source`; the search footer names the
  desk. Being an ordinary catalog-side filter, it also arms the inner-window
  honesty hint (a clean-looking short page under the filter announces
  `page may be incomplete under these filters — raise --limit`). An unknown
  axis is refused naming the known set.

- **`nabu axis [NAME]`** — the desk *card*, the `nabu language` mold pointed
  at a whole desk. Bare `nabu axis` lists every desk with its persona line;
  `nabu axis celtic` prints the full card: the persona verbatim, the
  membership rationale, every member source with its enablement and live
  holdings (documents/passages, entries, languages, license mix — a member
  holding nothing says so), the desk's language codes with one merged
  doc-or-entry count each (holdings descending — a multilingual pack's
  three-document spillover reads honestly beside a 40K holding; compact
  shows ten codes, `--long` lifts), the aggregate gold-lemma coverage
  across the desk's held languages, and the shipped affordances
  (`list --axis NAME`, `sync NAME`). Zero fields are suppressed; no corpus
  yet still prints the persona and membership, holdings reading
  `no database`. The reverse view rides `nabu language CODE`: its `axes:`
  line names the desks whose shelves hold the code.

  **Multilingual packs and attribution.** A source marked
  `multilingual: true` in `config/sources/` (UD's ~40 treebanks, WOLD's
  41 vocabularies, the per-language Wiktionary reconstruction extracts) is
  a pack whose language list is structurally unbounded — its whole-source
  `axes:` union describes no single held language. The count-less
  attribution surfaces therefore exclude packs: the language card's
  `axes:` line only names desks whose *dedicated* sources hold the code
  (three Hebrew treebank documents no longer drag a pack's twelve desks
  onto the `hbo` card), and the desk card's gold-lemma coverage sums only
  over languages its non-pack members hold. The counts-bearing
  `languages:` line deliberately *keeps* pack holdings — there a
  three-document spillover reads as `3` beside a 40K holding, and the
  counts are the honesty mechanism. A fixed exclusion was chosen over a
  dominance threshold: any tuned cutoff is an era-bound census claim that
  rots as packs grow.

  ```
  nabu enable celtic                    # first time: the desk onto this box's profile
  nabu sync celtic                      # the celtic desk's enabled members
  nabu sync --axis celtic,italic --parse-only
  nabu list --axis                      # the whole census, grouped by desk
  nabu list --axis slavic               # one desk's shelves
  nabu status --axis celtic,italic      # two desks' health
  nabu axis celtic                      # the Celticist's desk card
  nabu search μηνιν --axis celtic       # search scoped to the celtic shelves
  nabu export --format jsonl --axis biblical > scripture.jsonl
  ```
