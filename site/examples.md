---
title: Examples
permalink: /examples/
description: >-
  Worked examples of the Nabu library in use, by discipline: classics,
  papyrology, Slavic philology, comparative linguistics, Assyriology,
  Hittitology, Egyptology, sinology, medieval Latin, Old English,
  Hebrew and biblical studies, Southeast Asian epigraphy, Byzantine book
  epigrams, Arabic lexicography, the inscriptions of the German lands, Turkology,
  the oldest Germanic languages, Old Norse, the Uralic languages and one
  Buddhist term followed through Sanskrit, Pāli and Tibetan.
---

{% assign census = site.data.census -%}
{% assign src = site.data.sources.sources -%}
Worked walk-throughs, one per discipline, using real commands and output
from live runs between July and December 2026 (each section notes its
date where it matters). Nothing below is a mock-up; trims are marked
with ellipses. Each discipline is also a **research desk** — one of the
{{ census.desks }} [desks]({{ '/axis/' | relative_url }}), where that
desk's shelves, instruments, CLI recipes and terminal setup live on one page.

## For the classicist

*The [Classical desk]({{ '/axis/classical/' | relative_url }}).*

The Perseus Greek and Latin canons and First1KGreek put 2,209 Greek and
Latin editions on the desk, 872 of them with aligned English translations —
`show <urn> --parallel` pairs Vergil or Homer line by line (an example
appears on the [Tools]({{ '/tools/' | relative_url }}) page). Proximity
search supports collocation questions in the manner of the TLG interface,
and is aware of lemmas, so suppletive paradigms do not escape it. A simple
example — where does λόγος stand within five words of θεός? (live run of
24 December 2026)

```
$ bin/nabu search λόγος --near θεός --window 5 --lang grc --limit 3
urn:nabu:glaux:2042-005:1090084 [grc]
  οὐ γὰρ ἐν τῇ ἐπινοίᾳ τῇ [λόγος] ἐστὶν ἡ [θεός], οὐ -δὲ ἐν τῇ θεὸς ἡ λόγος.
urn:nabu:glaux:2042-005:1090947 [grc]
  …τηρήκαμεν ἐξετάζοντες τί διαφέρει τὸ" ὁ [θεός]" τοῦ" θεός" καὶ" ὁ [λόγος]" τοῦ" λόγος".
urn:cts:greekLit:tlg2934.tlg007.cllg-grc1:73 [grc]
  Εἰ ὁ [θεὸς] [λόγος] καὶ ὁ πατὴρ κατά τί εἰσι δύο, ἡ δὲ σὰρξ…
3 hits (both terms bracketed; snippet shows the text as stored)
```

The first two hits are Origen's commentary on John, weighing ὁ θεός
against θεός and ὁ λόγος against λόγος — read here in GLAUx's
machine-lemmatized edition of the canon — and the third is John of
Damascus *Against the Jacobites*: the prologue's two words followed
across six centuries of argument about them, in a single query over
every Greek shelf.

## For the Latinist, across a millennium and three tiers

*The [Classical]({{ '/axis/classical/' | relative_url }}) and
[Romance]({{ '/axis/romance/' | relative_url }}) desks — live run of
3 September 2026.*

Latin in this library runs from archaic dedications to Migne's
Patrologia, and lemma search answers across all of it — with every
annotation honestly labelled by *who made it*. One dictionary form, three
tiers in three hits:

```
$ bin/nabu search --lemma gratia --lang lat --limit 3
urn:nabu:ceipom:88:97 [lat] [equivalence]  gratia → gratia  (Favor which one finds with others)
  Orcevia Numeri [uxor] / nationu(s) gratia / Fortuna Diovo fileia / Primogenia / donom dedi
urn:nabu:corph:0016:S0016-2 [lat]  gratia → gratias  (Favor which one finds with others)
  Finit amen deo gratias ago oroit do dimmu . , . .
urn:nabu:digiliblt:dlt000003:116 [lat] [silver]  gratia → gratia  (Favor which one finds with others)
  gratia et bonae et malae rei causa;
3 hits (exact lemma match; text is pristine) — 1 silver (automatic lemmatization; --gold-only excludes) — 1 equivalence (scholar-curated Classical-Latin equivalents; --gold-only excludes)
```

An archaic Praeneste dedication answering through a scholar-curated
`[equivalence]`, an Insular colophon on gold annotation, a late-antique
grammarian through machine (`[silver]`) lemmatization — and the summary
line tells you exactly which is which. `--gold-only` restricts to the
human-verified tier; the tier system itself ({{ census.gold_lemmas_m }}M
gold, {{ census.silver_lemmas_m }}M labelled silver annotations) is
written up in
[lemma enrichment](https://github.com/arvicco/nabu/blob/main/docs/lemma-enrichment.md).

Historical *stages* are a filter of their own — `--lect lat:med` keeps
only shelves resolving to Medieval Latin, so a formula query stays inside
its period:

```
$ bin/nabu search misericordia --lect lat:med --limit 2
urn:nabu:corpus-corporum:8706:d15.p1 [lat]
  …mino quoniam bonus: quoniam in aeternum [misericordia] ejus. Confitemini Deo deorum: quoniam i…
urn:nabu:corpus-corporum:9349:d142.p1 [lat]
  …mino quoniam bonus, quoniam in aeternum [misericordia] ejus. Confitemini Deo deorum, quoniam i…
```

## For the papyrologist

*The [Epigraphy desk]({{ '/axis/epigraphy/' | relative_url }}) — papyri, stones and sherds.*

The library holds {{ src["papyri-ddbdp"].documents_display }} documents of
the Duke Databank of Documentary Papyri and the papyri.info literary
papyri (as of {{ site.data.sources.as_of }}), with the Leiden editorial
conventions preserved. Fragment search is
built for damaged texts: type the line as the edition prints it, brackets
and all, and the trigram index matches it inside words (live run of 24
December 2026):

```
$ bin/nabu search --fuzzy ']ανδρα μοι εν['
urn:nabu:ddbdp:bgu:6:1470:ctr:6 [grc]
  μαρτυροι. [ανδρα μοι εν]νεπε μουσα πολυτρο
urn:nabu:elephantine:016317:concave.6 [grc]
  μαρτυροι. [ανδρα μοι εν]νεπε μουσα πολυτρο-
2 hits (fuzzy substring; highlights are diacritic-folded)
fuzzy index covers: edb, edcs, edh, edr, elephantine, latinnow, open-etruscan, oracc, papyri-ddbdp
```

— BGU 6.1470, a Hellenistic writing exercise that breaks off mid-word
through the *Odyssey*'s opening line (…Μοῦσα πολύτρο[πον), found once in
the papyri and again in the Elephantine archive's record of the same
sherd. Since the papyri
carry HGV dating and provenance, chronological and geographic filters
compose with any search: `search 'στρατηγ*' --from 101 --to 300 --place
oxyrhynch%` scopes to the Oxyrhynchite strategoi of the second and third
centuries.

## For the sinologist

*The [Sinitic desk]({{ '/axis/sinitic/' | relative_url }}) — live run of
3 September 2026.*

Classical Chinese writes without word boundaries, which defeats ordinary
full-text engines; since September 2026 the library maintains a dedicated
character-pair index over the Sinitic, Korean and Japanese shelves, so a
Han query is exact, fast, and never depends on guessed segmentation. The
six dragons of the *Yijing*'s first hexagram, across three corpora in one
query:

```
$ bin/nabu search 六龍 --limit 3
urn:nabu:classical-modern:汉书:志:礼乐志:298 [lzh]
  吾知所乐，独乐[六龙]，六龙之调，使我心若。
urn:nabu:cbeta:X37n0675:0802a05 [lzh]
  槃如晝夕窹，遠離夢想也。倒正如[六龍]舞，以六龍
urn:nabu:cbeta:X86n1600:0170a04 [lzh]
  乘[六龍]以御天。知時之乘六龍，則知一句之具三
3 hits (snippet shows the text as stored; matching is fold-aware)
```

— the *Book of Han*'s music treatise (in simplified-character
transmission, found by the same fold-aware query) beside two Buddhist
commentaries quoting the *Yijing* line 乘六龍以御天, "riding the six
dragons to drive across the sky." The character itself then goes on the
desk — one card from modern readings back to Old Chinese:

```
$ bin/nabu char 龍
龍  U+9F8D  ·  16 strokes  ·  radical 212 龍 dragon
…
readings (ja, KANJIDIC2):
  on: リュウ、リョウ、ロウ
  kun: たつ、いせ
…
readings (sinoxenic, Unihan):
  Mandarin: lóng
  Korean (hangul): 룡:0E 용:0
  Vietnamese: long
…
Old Chinese (Baxter-Sagart):
  [baxter-sagart-oc] dragon
    OC: *[mə]-roŋ
    MC: ljowng (l- + -jowng A)
    pinyin: lóng
…
```

## For the slavist

*The [Slavic desk]({{ '/axis/slavic/' | relative_url }}).*

The Old Church Slavonic canon is held complete across its editions:
Marianus, Zographensis, Assemanianus, Savvina kniga, and Suprasliensis
(folio-line cited, with hyphen-split words searchable whole), beside Old
East Slavic from birchbark letters to Ruthenian chancery texts, and the
~1000 CE Freising Manuscripts in three aligned transcription layers. The
gospel codices join the New Testament alignment hub, so
`align REF --collate` turns the witnesses into a working apparatus — a
raw-token diff per script family, with the four Helsinki-transliteration
codices collated against each other and the Cyrillic witnesses set beside
them, honestly uncollated, because a mechanical fold cannot bridge the two
transcription systems. One verse across the tradition:

```
$ bin/nabu align "MARK 2.3"
…
marianus — Codex Marianus [chu]   license: nc
  urn:nabu:proiel:marianus:36421
    Ꙇ придѫ къ немоу носѧште ослабленъ жилами. носимъ четꙑрьми.
…
```

The Rus' Primary Chronicle is held line by line in thirteen witnesses —
the Laurentian, Trinity, Radziwiłł, Academy, Hypatian and Khlebnikov
copies, three copies of the Novgorod First Chronicle where it runs parallel,
the editions of Bychkov (1872), Shakhmatov (1916) and Likhachev (1950), and
Ostrowski's critical text (2003), in D. Birnbaum's collation. Its first line, where only the Khlebnikov copy
names Nestor:

```
$ bin/nabu align "pvl 0.1" --collate
  [orv/Cyrillic] 10 witnesses, base Academy copy (aka)
    = aka    Повѣсть временных лѣтъ. черноризца феѡдосьева.
      ipa    временных лѣтъ. → временныхъ лѣт.; феѡдосьева. → федосьева
      lav    Повѣсть временных лѣтъ. черноризца феѡдосьева. → Се повѣсти времѧньных лѣт.
      rad    (agrees with base)
      xle    Повѣсть → Пѡвѣсти; лѣтъ. → лѣт. нестера; феѡдосьева. → федѡосїева
      ost    временных → временьныхъ; черноризца феѡдосьева. → чьрноризьца Феодосиева
…
```

Since the autumn 2026 waves the desk reaches past the canon on every side: nine
Wikisource cones from Serbian epic song to the Old East Slavic chronicles,
the complete Ipatiev chronicle, the 1488 Prague Bible, the long
Slovenian prose of KDSP, Slovene and Croatian Protestant prints,
the Croatian school canon and the Serbian novel, Scripta Bulgarica's
medieval monuments, Brückner's etymological dictionary of Polish and
Nasovič's Belarusian dictionary on the reference shelf, and the German
Slavistics canon — Miklosich to Jagić's *Archiv* — as a reference shelf
of its own.

## For the comparativist

*The [Etymology desk]({{ '/axis/etym/' | relative_url }}).*

The reconstruction shelf walks attested words to their proto-forms and
cognates, with corpus attestation counts at every step:

```
$ bin/nabu etym богъ --lang chu
богъ [chu] → *bogъ [sla-pro] — gloss: god
← *bʰeh₂g- [ine-pro] — gloss: to divide, distribute, allot
  reflexes: [grc] ἔφᾰγον, [sa] भक्ष (bhakṣá), …
```

Pure-ASCII input works for reconstructed forms (`etym bhewgh`). The
`cognates` command then crosses this crosswalk with the alignment hub:
verses where the witnesses use reflexes of the same root, found without any
surface resemblance —

```
$ bin/nabu cognates "LUKE 14.34" --langs got,chu
LUKE 14.34  *sḗh₂l [ine-pro · attribution]
    chu  соль — attested as солъ
    got  salt
```

The whole Gothic × OCS New Testament yields roughly 300 such verses across
30 roots in under a second (*hlaifs* ~ хлѣбъ, *malan* ~ млѣти, *menoþs* ~
мѣсѧць), and each hit is labelled with the dictionary shelf on which the
two languages meet — a Proto-Germanic meet for a Slavic word reads as a
likely borrowing, not common descent.

## For the Old English scholar

*The [Germanic desk]({{ '/axis/germanic/' | relative_url }}) — live run
of 3 September 2026.*

The Anglo-Saxon Poetic Records sit beside the prose, the Bosworth-Toller
dictionary, and the runic and continental Germanic shelves. The formula
miner reads oral-formulaic poetry the way its scholarship does — by
finding the repeated building blocks and counting them:

```
$ bin/nabu formulas aspr --min-count 5
formulas in aspr — 30550 passages / 175736 tokens
13×  ic waes ond mid
     e.g. urn:nabu:aspr:A3.11:59, urn:nabu:aspr:A3.11:60, urn:nabu:aspr:A3.11:61
12×  ond thaet word acwaeth
     e.g. urn:nabu:aspr:A2.6:1071, urn:nabu:aspr:A3.1:316, urn:nabu:aspr:A3.1:474
12×  saga hwaet ic hatte
     e.g. urn:nabu:aspr:A3.22.3:72, urn:nabu:aspr:A3.22.8:8, urn:nabu:aspr:A3.22.10:11
…
```

*Saga hwæt ic hatte* — "say what I am called" — is the Exeter Book
riddles' closing refrain, surfacing here with the exact riddles that use
it; the speech formulas (*ond þæt word acwæð*) rank right beside it. The
Germanic ladder also runs downward in time: the Corpus of Middle English
Prose and Verse, the EEBO-TCP transcriptions of the first printed books in
English, and the Deutsches Textarchiv's German print corpus (1473–1969)
are all on the shelves.

## For the assyriologist

*The [Cuneiform desk]({{ '/axis/cuneiform/' | relative_url }}).*

The cuneiform shelf now holds {{ src.oracc.documents_display }} ORACC
documents (CC0, as of {{ site.data.sources.as_of }}) across more than a
hundred projects — the complete State
Archives of Assyria, the ePSD2 corpora with the Ur III administrative
mass, the Achaemenid trilinguals, and the Oracc CC0 project pack — with upstream
gold lemmatization feeding `search --lemma` for Akkadian and Sumerian.
Beside it sit the CDLI's 353,156 catalogued artifacts (135,201 of them
transliterated: proto-cuneiform and proto-Elamite's only machine-readable
home), the eBL Fragmentarium's 23,288 fragments with inline English, and
the Sumerian literary canon in two scholarly editions (ETCSL beside
ePSD2, deliberately unmerged, meeting at reference edges — all
synchronized 19 July 2026). A state letter reads with its facing English,
line-anchored:

```
$ bin/nabu show urn:nabu:oracc:saao-saa01:P224395:o.1-o.3 --parallel
:o.1  akk  a-na LUGAL EN-ia
:o.2  akk  ARAD-ka {1}10-ha-ti
…     eng  To the king, my lord: Your servant Adda-hati. …
```

And the shelf rewards browsing:

```
$ bin/nabu show --random --source oracc
urn:nabu:oracc:rinap-rinap1:Q003443:1 [akk]
  a-di {KUR}sa-u₂-e KUR-e ša ina {KUR}lab-na-na-ma it-tak-ki-pu-u₂-ni
  document: urn:nabu:oracc:rinap-rinap1:Q003443 — Tiglath-pileser III 30
  source: oracc   license: open   sequence: 0   revision: 1
```

— a royal inscription of Tiglath-pileser III, "as far as Mount Saue, which
abuts Lebanon."

## For the hittitologist

*The [Hittite desk]({{ '/axis/hittite/' | relative_url }}).*

TLHdig (Hethitologie-Portal Mainz) brings >98% of the published Hittite
tablet fragments: 23,486 manuscripts in 663 CTH compositions, each line
carrying transliteration, Unicode cuneiform, and upstream's candidate
morphological analyses — served at an honest silver tier (only
upstream-disambiguated analyses mint searchable lemmas; the rest ride as
annotations). The UD HitTB treebank adds 1,309 gold-lemmatized words from
Hoffner & Melchert's grammar; a Zenodo corpus of glossed Hittite texts
with German translations rides beside it, and the Annotated Corpus of
Luwian Texts (held research-private, never redistributed) brings the
Hieroglyphic Luwian inscriptions of Iron Age Anatolia, each clause with
full morphology and a sign-by-sign transliteration. The Anatolian reflex
columns of the comparative shelf light against the corpus:

```
$ bin/nabu search --lemma ḫūmant --lang hit     # "all/every" across the corpus
urn:nabu:tlhdig:101:tlh:kub.21.9:7 [hit] [silver]  ḫumant → ḫu-u-ma-an-da
  e-e]p-ta KUR.KUR°ḪI.A°-ia-ši ḫu-u-ma-an-da za-aḫ-ḫ[e-er]
…

$ bin/nabu etym water                           # the textbook heteroclite, now corpus-attested
  ← *wódr̥ [ine-pro] — Wiktionary — Proto-Indo-European …
  [hit] 𒉿𒀀𒋻 (wātar) — silver 704 passages
```

Both runs are pasted live (19 July 2026, trimmed lines marked).

## For the biblical scholar

*The [Biblical desk]({{ '/axis/biblical/' | relative_url }}) — one text across every witness language.*

The New Testament is held in its critical and Byzantine editions, in the
Greek manuscripts transcribed one by one, and in the early versions —
Latin, Gothic, Classical Armenian, the Old Church Slavonic codices, Old
English, Sahidic and Bohairic Coptic, Syriac — down to the medieval
Castilian Bibles and English, and one command renders any verse across
every witness that attests it, each row carrying its license label (a
fuller run opens the [Home]({{ '/' | relative_url }}) page):

```
$ bin/nabu align "MARK 2.3"
MARK 2.3 — New Testament (parallel witnesses)
  30 of 375 witnesses attest this ref
…
```

(live run of 24 December 2026; the witnesses that lack the verse — papyri
and manuscripts that do not contain Mark, the manuscripts of Ephesians — are
named on the line after the count).

The Old Testament axis grew its Hebrew legs on 18 July 2026: `align
"GEN 1.1"` now renders the Masoretic text (byte-verbatim Leningrad Codex,
twice — OSHB and the ETCBC's BHSA) beside the Septuagint, the Vulgate,
the English, and Targum Onkelos's Aramaic — six witnesses per verse, seven
since the Peshitta joined as the Syriac leg — with
the Greek/Hebrew Psalm numbering divergence mapped rather than hidden:
`align "PSA 22.1"` shows the Hebrew witnesses' 23.1, labelled as such.
Dictionary lookups close the loop — the LSJ entry for μῆνις resolves its
citations to live passages in the catalog (see
[Tools]({{ '/tools/' | relative_url }})).

## For the Egyptologist

*The [Egyptian desk]({{ '/axis/egyptian/' | relative_url }}); live run of 11 December 2026.*

Three millennia of Egyptian sit on one desk: the TLA/BBAW sentence
corpus with gold lemmatization, its dictionary keyed by the same lemma
ids, the TLA's demotic sentences, Coptic Scriptorium's literary Coptic,
and the Coptic lexicon with a crosswalk back to the older stages. One
word can be followed the whole way. *ꜥnḫ*, "life", is also the oath
"as … lives"; a lemma search finds Akhenaten renewing his oath in year
8 on an Amarna boundary stela:

```
$ bin/nabu search --lemma ꜥnḫ --source aes --limit 3
…
urn:nabu:aes:bbawamarna:25IKMZZWRBARVG5WSM7JVGVBDE:IBUBd4z2PQQk302yrCb78DfPY9M [egy]  ꜥnḫ → ꜥnḫ  ([Zeichen für Sandalenriemen])  ‘Eid; leben’
  wḥm pꜣ ꜥnḫ m rnp,t-zp 8 tp,j ꜣḫ,t ⸢8⸣ jw =⸢tw⸣ m Ꜣḫ,t-Jtn [jw] pr-ꜥꜣ ꜥnḫ-(w)ḏꜣ-s(nb) ꜥḥꜥ ḫꜥi̯.w ḥr w…
…
```

Centuries later, the same oath in demotic, with the TLA's German
beside it:

```
$ bin/nabu show urn:nabu:tla-hf:demotic-v18:10836 --parallel deu
urn:nabu:tla-hf:demotic-v18 — TLA Demotic sentences, corpus v18, premium [egy]
  parallel: urn:nabu:tla-hf:demotic-v18-de — TLA Demotic sentences, corpus v18, premium — German translation [deu]
  aligned by citation: 1 paired, 0 egy only, 0 deu only
  :10836
    egy  ꜥnḫ ꞽmn ꜥnḫ pr-ꜥꜣ
    deu  Bei Amun und beim Pharao!
```

The Coptic lexicon closes the chain: its entry for ⲱⲛϩ, "live", points
back to the hieroglyphic and the demotic lemma, and the same lemma
gathers the word in the monks' sayings. The sign itself has a card —
Unicode's data, JSesh's code and variants, and a count of where it
stands in the corpus:

```
$ bin/nabu links urn:nabu:dict:ccl:C5508
links of urn:nabu:dict:ccl:C5508 — ⲱⲛϩ — Comprehensive Coptic Lexicon (CCL v1.2)
etymology (2):
  → urn:nabu:dict:aed:tla38530 — ꜥnḫ — Ägyptische Wortliste (TLA — Ancient Egyptian Dictionary) [egy]  ⲱⲛϩ ← TLA 38530 (hieroglyphic; ORAEC crosswalk)
  → urn:nabu:dict:tla-demotic:995 (not in catalog)  ⲱⲛϩ ← TLA demotic 995 (ORAEC crosswalk)
$ bin/nabu search --lemma ⲱⲛϩ --source coptic-scriptorium --limit 1
urn:nabu:coptic-scriptorium:ap.122.monbeg:1.1 [cop]  ⲱⲛϩ → ⲱⲛϩ  (live)
  ⲁϥϫⲟⲟⲥ ⲛϭⲓ̇ⲁ̇ⲡⲁ ϩⲩⲡⲏⲣⲉⲭⲓⲟⲥ · ϫⲉⲟⲩϣⲏⲛ̇ ⲛⲱⲛϩ ⲉ̇ϥⲡⲏⲧ ⲉⲡϫⲓⲥⲉ ⲡⲉ ⲡⲉⲑⲃ̇ⲃ̇ⲓ̇ⲟ̇ ⲛ̇ϩⲏⲧ
$ bin/nabu char 𓋹
𓋹  U+132F9  ·  S34 (Gardiner/JSesh)  ·  core
A tie or strap, used with sandals (ankh sign).
…
function: Logogram (life)
value: ꜥnḫ
…
JSesh:
  values (MdC): anx (phonogram, keyboard)
  variants: S34A V39A
…
in the wild: 3825 sign(s) across 3050 passage(s) (aes + tla-hf annotations) · …
```

For the Coptologist, the dialects stand side by side. John 1.1 in
Sahidic and in Bohairic: ⲛⲟⲩⲧⲉ against ⲛⲟⲩϯ for "God" (both from *nṯr*),
and Bohairic borrowing Greek ⲁⲣⲭⲏ where Sahidic says ϩⲛⲧⲉϩⲟⲩⲉⲓⲧⲉ:

```
$ bin/nabu align "JOHN 1.1"
…
sahidica NT (Sahidic Coptic) — 43_John [cop]   license: nc
  urn:nabu:coptic-scriptorium:nt.john.sahidica:1.1
    ϩⲛⲧⲉϩⲟⲩⲉⲓⲧⲉ ⲛⲉϥϣⲟⲟⲡ ⲛϭⲓⲡϣⲁϫⲉ ⲁⲩⲱ ⲡϣⲁϫⲉ ⲛⲉϥϣⲟⲟⲡ ⲛⲛⲁϩⲣⲙⲡⲛⲟⲩⲧⲉ ⲁⲩⲱ ⲛⲉⲩⲛⲟⲩⲧⲉ ⲡⲉ ⲡϣⲁϫⲉ .

bohairic NT (Bohairic Coptic) — 04_John [cop]   license: attribution
  urn:nabu:coptic-scriptorium:nt.john.bohairic:01.1
    ϧⲉⲛⲧⲁⲣⲭⲏ ⲛⲉⲡⲓⲥⲁϫⲓ ⲡⲉ ⲟⲩⲟϩ ⲡⲓⲥⲁϫⲓ ⲛⲁϥⲭⲏ ϧⲁⲧⲉⲛⲫⲛⲟⲩϯ ⲟⲩⲟϩ ⲛⲉⲟⲩⲛⲟⲩϯ ⲡⲉ ⲡⲓⲥⲁϫⲓ .
…
```

Below the literary Coptic runs the magical. The Würzburg Kyprianos
database gives each spell line by line with its English; an exorcism
adjures its demons to leave "God's creature":

```
$ bin/nabu show urn:nabu:kyprianos:t239 --parallel eng
urn:nabu:kyprianos:t239 — Exorcism of power [cop]
  parallel: urn:nabu:kyprianos:t239-en — Exorcism of power [eng]
…
  :26
    cop  ⲕⲉϩ ⸗ ϯ̅ⲧ̅ⲣ̅ⲁ̅ ⸗ ⲑ̅ⲁ̅ⲡ̅ⲁ̅ⲥ̅ ⸗ ϯ̅ⲧ̅ⲣ̅ⲁ̅ ⲑ̅ⲁ̅ⲡ̅ⲁ̅ⲟ̅ϩ̅ ⸗ ⲉⲑⲟⲟⲩ =
    eng  I adjure ⟨you⟩, Thapas! I adjure ⟨you⟩, Thapaoh, who are evil,
  :27
    cop  ϫⲉⲕⲁⲥ ⲧⲉⲣⲃⲱⲕ ⸗ ⲥⲁ · ⲉⲃⲁⲗ · ⲡⲧⲁⲙⲓⲁ · ⲡ̇ⲛⲟⲩⲧⲉ
    eng  that you you go out of God’s creature!
  :28
    cop  ⲁⲡⲡ̅⳪̅ ϫⲟⲟⲥ : ϩⲓ ⲧⲉϥⲧⲁⲡⲣⲁ ⲛⲓⲙ ⲙⲁⲃ ϫⲉ ⲛⲉ-
    eng  The Lord said with his own mouth,
…
```

People can be followed from object to object. Persons and Names of the
Middle Kingdom holds every attestation of a person with the titles as the
inscription writes them. The treasurer Ikhernofret of the famous Abydos
stela (Berlin ÄM 1204) is one search away, and the same title and name
turn up on stelae now in Cairo, Geneva and London:

```
$ bin/nabu search "jmj-rꜣ ḫtmt jj-ẖr-nfrt" --source pnm --limit 10
urn:nabu:pnm:452:21779 [egy]
  [jmj-rꜣ] ḫtmt jj-ẖr-nfrt
urn:nabu:pnm:597:21780 [egy]
  [jmj-rꜣ] ḫtmt jj-ẖr-nfrt
…
urn:nabu:pnm:192:7665 [egy]
  jrj-pꜥt; ḥꜣtj-ꜥ; ḫtmw-bjtj; smr-wꜥtj; [jmj-rꜣ] prwj nbw; jmj-rꜣ prwj-ḥḏ; ḥrj-sštꜣ n md…
…
7 hits (snippet shows the text as stored; matching is fold-aware)
$ bin/nabu show urn:nabu:pnm:192:7665
urn:nabu:pnm:192:7665 [egy]
  jrj-pꜥt; ḥꜣtj-ꜥ; ḫtmw-bjtj; smr-wꜥtj; jmj-rꜣ prwj nbw; jmj-rꜣ prwj-ḥḏ; ḥrj-sštꜣ n mdw-nṯr; wr jdt m pr-nsw; jmj-rꜣ ḫtmt jj-ẖr-nfrt
  document: urn:nabu:pnm:192 — Berlin ÄM 1204
```

And the copyists speak for themselves. The PAThs colophons hold the
notes scribes wrote at the end of their books; one from the monastery
of Apa Shenoute laments "woe is me, for a time comes when I am no more:
the hand will perish, the writing will remain":

```
$ bin/nabu search "ⲛⲁⲧⲁⲕⲟ" --source paths-colophons
urn:nabu:paths-colophons:colophon.67:1 [cop]
  …ⲁⲛⲟⲕ ϫⲉϣⲁⲣⲉ|ⲟⲩⲟⲉⲓ ϣⲱⲡⲉ ⲛϯϣⲟⲟⲡ ⲁⲛ | ⲧϭⲓϫ [ⲛⲁⲧⲁⲕⲟ] ⲡⲉⲥϩⲁⲓ̈ | ⲛⲁⲙⲟⲩⲛ ⲉⲃⲟⲗ. |(35) ⲁⲩⲱ ⲛⲧϥϫⲱⲕ…
```

## For the student of pre-Roman Italy

*The [Italic desk]({{ '/axis/italic/' | relative_url }}).*

Seven fragmentary languages landed 18 July 2026, most in their only
machine-readable form: the oldest Latin in existence, the complete
Iguvine Tables in Umbrian, Etruscan with a scholarly glossary, Oscan in
Greek script from Messina, and the Alpine corpora of Lepontic and Raetic.

```
$ bin/nabu show urn:nabu:ceipom:2:2
  Manios med fhefhaked Numasioi         # the Fibula Praenestina, 7th c. BCE
$ bin/nabu show urn:nabu:ceipom:995     # the Iguvine Tables, all 688 sentences
$ bin/nabu define avil                  # Etruscan "year" (ETP glossary)
$ bin/nabu etym pompeii
  Pompeii [lat] (loan) → *pompe [osc] ← *kʷenkʷe [itc-pro] "five"
```

## For the Hebraist

*The [Hebrew desk]({{ '/axis/hebrew/' | relative_url }}) — and its [terminal setup]({{ '/axis/hebrew/' | relative_url }}#terminal-setup) for right-to-left reading.*

The Masoretic text is held byte-verbatim — the Leningrad Codex's
combining-mark order is never normalized away — with full morphology,
ketiv/qere both preserved, and the verse-aligned Aramaic of the Targums
beside it. The ETCBC's BHSA adds clause-level syntax, the Dead Sea
Scrolls (Abegg's transcriptions, 1,001 scrolls) sit beside the codices,
and the augmented-Strong's lexicon resolves every OSHB lemma to its BDB
entry — all live since 19 July 2026.

```
$ bin/nabu show urn:nabu:oshb:gen:1.1
  בְּרֵאשִׁ֖ית בָּרָ֣א אֱלֹהִ֑ים …
$ bin/nabu align "GEN 1.1"              # seven witnesses: MT ×2, LXX, Vulgate, English, Onkelos, Peshitta
```

Rabbinic literature stands beside the Bible: Sefaria's library, the
Babylonian Talmud fully pointed by Dicta, the Mishnah and Tosefta read
from their manuscripts by the Digital Mishnah Project, the Cairo
Geniza's documents and a shelf of printed responsa, with Jastrow's
dictionary of the Targumim, Talmud and Midrash entry by entry on the
reference shelf.

## For the southeast asianist

*The [Southeast Asia desk]({{ '/axis/sea/' | relative_url }}) — opened
September 2026; live run of 3 September 2026.*

The Indic cosmopolis at its eastern edge: the DHARMA project's Old Khmer,
Cham, Old Javanese, Pyu and Nusantara epigraphy, the Bagan inscriptions
of Old Burmese, and the Old Javanese Wordnet as the desk's glossary. The
shelf rewards a blind draw — every record carries its edition credit and
resolved language stage:

```
$ bin/nabu show --random --source dharma-khmer
urn:nabu:dharma-khmer:INSCIK00299-24:1 [okz-Latn]
  .kṣuradhāraparvvata . qnak· ta lvac· tamrya qseḥ yāna . pāduka . cap· ta vrāhmaṇa nu jeṅ(·) …
  document: urn:nabu:dharma-khmer:INSCIK00299-24 — K. 299-24. Eastern section of southern gallery of Angkor Wat (the hell and heaven gallery), 12th century
  source: dharma-khmer   license: attribution   sequence: 0   revision: 1
  credit: DHARMA — Corpus des inscriptions khmères (the Cœdès K-numbers) (ERC no. 809994, EFEO/CNRS; erc-dharma on GitHub). Cite the corpus and its editors wherever used.
  lect: okz~latn (codemap)
…
```

— the hell-and-heaven gallery of Angkor Wat, naming the razor-edged
mountain Kṣuradhāraparvata and the sinners it awaits: elephant thieves,
horse thieves, and those who show contempt for brahmins and pandits.

## For the Byzantinist

*The [classical desk]({{ '/axis/classical/' | relative_url }}); live run of 27 November 2026.*

The Database of Byzantine Book Epigrams holds the verses scribes and
patrons wrote into Greek manuscripts, each one twice: as it stands in a
given manuscript, in that scribe's spelling, and as the normalized text
the editors establish for a family of copies, with translations beside
it. The best-known colophon of them all — the scribe reaching the end of
his book like a traveller sighting home — can be followed from copy to
copy:

```
$ bin/nabu search "ξένοι χαίρουσιν πατρίδα" --source dbbe
…
urn:nabu:dbbe:occurrence-17562:1 [grc]
  Ὥσπερ [ξενοὶ] χαίρουσιν ἰδεῖν | πατρίδα·
…
47 hits

$ bin/nabu show urn:nabu:dbbe:occurrence-17562
urn:nabu:dbbe:occurrence-17562 — … (PARIS - Bibliothèque Nationale de France (BNF) - Coisl. 231, f. 187v) [grc]
  date: 1001–1100 CE
  facets: genre=Scribe-related epigram · metre=Dodecasyllable · …
    :1  Ὥσπερ ξενοὶ χαίρουσιν ἰδεῖν | πατρίδα·
    :2  οὕτος καὶ τῶ γρά|φοντι τέλος βιβλίου:-

$ bin/nabu show urn:nabu:dbbe:type-2148          # the editors' normalized text
    :1  Ὥσπερ ξένοι χαίρουσιν ἰδεῖν πατρίδα,
    :2  οὕτως καὶ οἱ γράφοντες βιβλίου τέλος.

$ bin/nabu show urn:nabu:dbbe:type-2148-tr2149   # one of its nine translations
    :1  Like travellers rejoice upon seeing their homeland,
    :2  so too do scribes upon reaching the end of the book.
```

The eleventh-century Paris scribe wrote οὕτος for οὕτως and put the
writer in the dative; the search finds him anyway, because matching
folds accents and breathings while the stored text keeps every one.

## For the Arabist

*The [Arabic desk]({{ '/axis/arabic/' | relative_url }}); live run of 27 November 2026.*

Lane's *Arabic–English Lexicon* stands on the reference shelf beside the
classical Arabic prose of the OpenITI corpus. `define` answers from Lane
by root and form, with his authorities in their sigla, and from the
other Arabic dictionaries held:

```
$ bin/nabu define كتب
كَتَّبَ [ara] — An Arabic-English Lexicon (Lane) [attribution]  urn:nabu:dict:lane:n36626.1
  facets: root=كتب

2 كَتَّبَ See 1 and 4 ＝
-A2- كتّب النَّاقَةَ, inf. n. تَكْتِيبٌ, He tied the udder of the camel. (AZ, S.) ＝
-A3- كتّب الكَتَائِبَ, inf. n. تَكْتِيبٌ; (S, K;) and ↓ كَتَبَهَا; (TA;) (tropical:) He prepared the troops; …
…
```

## For the epigrapher of the German lands

*The [epigraphy desk]({{ '/axis/epigraphy/' | relative_url }}); live run of 27 November 2026.*

Three volumes of *Die Deutschen Inschriften* — Braunschweig, Greifswald,
Stralsund — are cited by their printed catalogue numbers, each
inscription on the object a passage of its own. A Greifswald grave slab
in St. Nikolai, with its owner's note, his initials and the slab's
number in the church floor:

```
$ bin/nabu show urn:nabu:dio-epidoc:di77-354
urn:nabu:dio-epidoc:di77-354 — Grabplatte für Joachim Wittling [deu]
  date: 1625 CE · St. Nikolai, Greifswald
  kind: mark/ownership + mark/label — upstream: "Eigentumsvermerk", "Nummerierung"
    :A1  DIESER STEIN VND BEGREBNIS GEHORET IOCHIM WITTLINCK VNDT SEINEN ERBEN ANNO 1625
    :B1  I W
    :C1  218
```

Beside them on the Germanic shelf stand the Herzog August Bibliothek's
hand-keyed editions — Hans Sachs's *Wittenbergisch Nachtigall* of 1523
page by page, and the letters of the nuns of Kloster Lüne in Latin and
Middle Low German.

## For the Turkologist

*The [Turkic desk]({{ '/axis/turkic/' | relative_url }}); live run of 27 November 2026.*

The three Orkhon inscriptions are held line by line in the runiform
script, each line with its transcription and a modern Turkish
translation. Tonyukuk opens his own stone in the first person — "I,
Bilge Tonyukuk, was born in the land of China; the Türk people were
subject to China":

```
$ bin/nabu show urn:nabu:tr-wikisource:tonyukuk:1-B1
urn:nabu:tr-wikisource:tonyukuk:1-B1 [otk]
  𐰋𐰃𐰠𐰏𐰀: 𐱃𐰆𐰪𐰸𐰸: 𐰋𐰤: 𐰇𐰕𐰢: 𐱃𐰉𐰍𐰲: 𐰃𐰠𐰭𐰀: 𐰶𐰠𐰦𐰢: 𐱅𐰇𐰼𐰚: 𐰉𐰆𐰑𐰣: 𐱃𐰉𐰍𐰲𐰴𐰀: 𐰝𐰇𐰼𐰼: 𐰼𐱅𐰃:
  document: urn:nabu:tr-wikisource:tonyukuk — Tonyukuk yazıtı (the Tonyukuk inscription)
  date: 716–726 CE · Bain Tsokto, Tuul valley (Mongolia)
```

A line can be found through its translation or its transcription as
well as through the runes, and the word for the sky and its god is on
the dictionary shelf in the same script:

```
$ bin/nabu search "Tonyukuk" --source tr-wikisource --translations
urn:nabu:tr-wikisource:tonyukuk:2-D8 [otk]  — Tonyukuk yazıtı (the Tonyukuk inscription)
  translation: …Bilge Kağan ilinde yazdırdım. Ben Bilge [Tonyukuk].
…
$ bin/nabu define 𐱅𐰭𐰼𐰃
𐱅𐰭𐰼𐰃 [otk] — Wiktionary — Old Turkic (kaikki.org extract) [attribution]
  gloss: sky; god
  etymon: ←(inherited) *teŋri [trk-pro]
```

Six centuries later, on the Black Sea steppe, the same word
stands in the Creed that a friar wrote down in Cuman, as Géza Kuun
printed it from the Codex Cumanicus in 1880 (the page text is
uncorrected OCR of the scan):

```
$ bin/nabu search "tengri" --source turkic-pd
urn:nabu:turkic-pd:kuun-codex-cumanicus-1880:360 [lat]
  … Inanirmen' barcaga erkli bir ata [tengri]ga (,) kokni jerni barca korunur korumes…
```

## For the Germanist

*The [Germanic desk]({{ '/axis/germanic/' | relative_url }}); live run of 29 November 2026.*

The oldest German is held word by word: the Referenzkorpus Altdeutsch
gives every Old High German and Old Saxon text with lemma, part of
speech and inflection. The opening of the Lord's Prayer shows three
voices of it — two Bavarian paternosters from Freising and Otfrid's
verse paraphrase:

```
$ bin/nabu search "fater unser" --source rea --limit 3
urn:nabu:rea:FP1_FreisingerPaternoster1:2 [goh]
  [fater] unser, du pist in himilum.
urn:nabu:rea:FP2_FreisingerPaternoster2:2 [goh]
  [fater] unser, der ist in himilom.
urn:nabu:rea:Otfrid:O_Otfr.Ev.2.21.27 [goh]
  [Fáter] unser gúato, bist drúhtin thu gimýato
```

The same words in the three sister languages come from three other
corpora on the desk — the Old Saxon Heliand, the West Saxon Gospels in
the York corpus of Old English prose, and the Icelandic Homily Book of
about 1150:

```
$ bin/nabu show urn:nabu:rea:Heliand:Hel_19.1600
urn:nabu:rea:Heliand:Hel_19.1600 [osx]
  Fadar ûsa firiho barno,
$ bin/nabu search "fæder ure þu þe eart" --source ycoe
…
urn:nabu:ycoe:cowsgosp.o3:Lk_[WSCp]:11.2.4540 [ang]
  [Ure] fæder þu ðe on heofone eart, si þin nam…
$ bin/nabu show urn:nabu:icepahc:1150.homiliubok.rel-ser:678
urn:nabu:icepahc:1150.homiliubok.rel-ser:678 [isl]
  , faðir vor, er ert á himnum.
```

A search by lemma finds a verb in whatever dialect spelling the scribe
used — *quedan*, "to say", as *chuit*, *quatun*, *Quid*:

```
$ bin/nabu search --lemma quedan --source rea
urn:nabu:rea:APB_PredigtsammlungB:2.S171.78 [goh]  quedan → chuit
  chuit " Diu kiloube ist tot ane dei uuerh ". 3.
urn:nabu:rea:APs_Altalemannische_Psalmen:S297.1 [goh]  quedan → quatun
  inti ni quatun die furi fuorun uuihi truhtines
…
```

Where a text is a translation, its Latin original is held beside it.
The Old High German Tatian opens the chapter on prayer against the
Latin it was made from:

```
$ bin/nabu show urn:nabu:rea:Tatian:T_Tat34 --parallel lat
urn:nabu:rea:Tatian — Tatian [goh]
  parallel: urn:nabu:rea:Tatian-lat — Tatian (Latein) [lat]
  :T_Tat34
    goh  Thanne ír betot, ni sít thanne sósó thie lihhizara, thie thar minnont in samanungu …
    lat  Et cum oratis, non eritis sicut hypochritæ, qui amant in sinagogis …
```

## For the Scandinavist

*The [Germanic desk]({{ '/axis/germanic/' | relative_url }}); live run of 8 December 2026.*

A saga is held twice: in a normalised reading edition and letter by
letter from the vellum. Gunnar's words on turning back at the slope,
from Njáls saga, come first from the Saga Corpus:

```
$ bin/nabu search "fögur er hlíðin" --source saga-corpus
urn:nabu:saga-corpus:f04:1.75.8.2 [isl]
  Þá mælti hann: «[Fögur] er hlíðin svo að mér hefir hún aldrei j…
```

The same sentence as the scribe of Möðruvallabók wrote it, from the
Menota archive, found by typing the manuscript's own spelling:

```
$ bin/nabu search "fogr er hliðin"
urn:nabu:menota:am-132-fol-njals-saga:27ra.27 [isl]
  at hliðarenda . ok mællti : [fogr] er hliðin , sua at
```

Where the manuscripts are lemmatised, one headword gathers every
spelling, in Norwegian and Icelandic hands alike — *konungr*, "king",
written *konongum* in a Norwegian law fragment and *conungr* in an
Icelandic history:

```
$ bin/nabu search --lemma konungr --source menota --limit 2
urn:nabu:menota:am-1056-ix-4to:2rA.2 [nor]  konungr → (no surface form)
  skal með konongum eða oðrum
urn:nabu:menota:am-113-b-fol:1r.16 [isl]  konungr → (no surface form)
  Harfagra , eſ fyrſtr varþ þeꜱ kynſ einn conungr
```

East of the mountains the same word runs through the Old Swedish
rhymed chronicle of Duke Erik:

```
$ bin/nabu search "konung erik" --source fornsvenska --limit 2
urn:nabu:fornsvenska:erikskronikan-ur-spegelbergs-bok-codex-holm-d2:3442.1 [sv]
  [konung] erik ok konung birge
urn:nabu:fornsvenska:erikskronikan-ur-spegelbergs-bok-codex-holm-d2:4788.1 [sv]
  [Konung] hakon ok konung Erik
```

And the shelf reaches forward into Danish literature: the opening line
of the national song, as Herman Bang quotes it in a novel, from the
Arkiv for Dansk Litteratur:

```
$ bin/nabu search "Der er et yndigt Land" --source adl --limit 1
urn:nabu:adl:bang05val:225.1 [da]
  [Der] er et yndigt Land,
```

## For the Uralicist

*The [Uralic desk]({{ '/axis/uralic/' | relative_url }}); live run of 24 December 2026.*

The Finnic oral poetry is held as its collectors wrote it down: the
Finnish Literature Society's *Old Poems of the Finnish People*, line by
line, each text with its year, parish, collector and song types. The
epithet formula *vaka vanha Väinämöinen*, "steadfast old Väinämöinen",
familiar from the Kalevala, is a phrase search, and `--count` says how
many recorded lines carry it:

```
$ bin/nabu search "vaka vanha väinämöinen" --source skvr --limit 2
urn:nabu:skvr:01102611:69 [krl]
  [Vaka] Vanha Väinämöinen
urn:nabu:skvr:01100160:19 [krl]
  [Vaka] vanha Väinämöinen
2 hits (snippet shows the text as stored; matching is fold-aware)
$ bin/nabu search "vaka vanha väinämöinen" --source skvr --count
144 passages match (every match counted under the filters)
```

One song opened whole — a Viena Karelian fragment of Väinämöinen's
birth song, the episode in which he is shot from his horse, written down
at Jyskyjärvi in 1889:

```
$ bin/nabu show urn:nabu:skvr:01100160
urn:nabu:skvr:01100160 — SKVR I1 16: Kappale Väinämöisen syntymärunosta [krl]
  source: skvr   license: attribution   revision: 1
  date: 1889 CE · Jyskyjärvi
  facets: collector=Meriläinen, Heikki · parish=Jyskyjärvi · region=Viena · song_type=Maailmansyntyruno · …
  passages (42):
    :1  Kappale Väinämöisen syntymärunosta.
    :2  Kohti karvalle piteli,
    :3  Karvalle ei koskettanut,
…
```

The same desk holds the Estonian runosongs of the Estonian Literary
Museum with the archive's normalized line beside each recorded one, the
Old Hungarian codices, Agricola's Finnish word by word, the Sámi
corpora of GiellaLT, the Samoyedic field recordings glossed morpheme by
morpheme, and the comparative shelves — UraLex's cognate sets and the
reconstructed vocabularies of Proto-Uralic, Proto-Finnic and
Proto-Saami.

## One word in three canons: dharma, dhamma, ཆོས

*The [Indic]({{ '/axis/indic/' | relative_url }}),
[Buddhist]({{ '/axis/buddhist/' | relative_url }}) and
[Tibetan]({{ '/axis/tibetan/' | relative_url }}) desks; live run of
25 December 2026.*

One term stands at the centre of three Buddhist canons, and the library
holds all three: Sanskrit in the Digital Corpus of Sanskrit, lemmatized
by hand; the Pāli canon from SuttaCentral, with its English translation
segment by segment; and the Derge Kangyur in Classical Tibetan. The
Sanskrit first. The lemma card dates the word and names who holds it:

```
$ bin/nabu lemma dharma
lemma dharma [san, xct] — first attested 8th c. BCE (composition) · last 17th c. CE (composition)
…
  top sources: dcs 11,545 gold · derge-kangyur 621 silver · ud 90 gold
…
```

The Kangyur's share is not Tibetan: those attestations are Sanskrit
names written in Tibetan script, which is why the card lists two
languages. A lemma search with `--near` asks where the word stands
beside *bodhisattva*, in whatever case either is inflected:

```
$ bin/nabu search --lemma dharma --source dcs --near bodhisattva --limit 3
urn:nabu:dcs:261:3047:388152 [san]
  bhagavānāha caturbhirmahāmate [dharma]iḥ samanvāgatā [bodhisattvā] mahāyogayogino bhavanti
urn:nabu:dcs:467:10745:653941 [san]
  bodhisattvo [bodhisattva] iti yadidaṃ bhagavannucyate katamasyaitadbhagavan [dharmas]yādhivacanaṃ yaduta bodhisattva iti nāha…
urn:nabu:dcs:467:10745:654222 [san]
  …bhagavan sarveṇa sarvaṃ sarvathā sarvaṃ [bodhisattva][dharmam] anupalabhamāno nāhaṃ bhagavan taṃ dharm…
3 hits (both terms bracketed; snippet shows the text as stored)
```

The second hit is Subhūti's question at the opening of the
*Aṣṭasāhasrikā*, the Perfection of Wisdom in Eight Thousand Lines: "of
what dharma is 'bodhisattva' a designation?" — and his answer, that he
sees no such dharma. Opened whole:

```
$ bin/nabu show urn:nabu:dcs:467:10745:653941
urn:nabu:dcs:467:10745:653941 [san]
  bodhisattvo bodhisattva iti yadidaṃ bhagavannucyate katamasyaitadbhagavan dharmasyādhivacanaṃ yaduta bodhisattva iti nāhaṃ bhagavaṃstaṃ dharmaṃ samanupaśyāmi yaduta bodhisattva iti
  document: urn:nabu:dcs:467:10745 — Aṣṭasāhasrikā — ASāh, 1
  source: dcs   license: attribution   sequence: 8   revision: 1
…
  date: 500 BCE – 400 CE (era) [composition — DCS time slot 2]
…
```

`define` reads the word in the dictionaries; Wiktionary's entry runs
from the Vedic sense to the Buddhist ones:

```
$ bin/nabu define dharma --dictionary wiktionary-sa --limit 1
…
धर्म [san] — Wiktionary — Sanskrit (kaikki.org extract) [attribution]  urn:nabu:dict:wiktionary-sa:धर्म:noun
  gloss: that which is established or firm, steadfast decree, statute, ordinance, law
  etymon: ←(inherited) *dʰér-mos [ine-pro]
…
1. that which is established or firm, steadfast decree, statute, ordinance, law
2. morality, virtue, righteousness, moral code, good deed
…
7. the law or doctrine of Buddhism
8. the ethical precepts of Buddhism
…
```

Monier-Williams answers the same command, as do the Digital Pāḷi
Dictionary and 84000's glossary for the two canons below; they are held
under non-commercial terms, so this page names them without quoting.

In Pāli the word is *dhamma*. A count of one form, the nominative
*dhammo*, across every Pāli shelf:

```
$ bin/nabu search dhammo --lang pli --count
20581 passages match (every match counted under the filters)
```

Matching folds the two ways of writing the nasal: typed with ṃ, "he
taught the Dhamma" finds SuttaCentral's ṁ spelling:

```
$ bin/nabu search "dhammaṃ desesi" --lang pli --limit 3
urn:nabu:suttacentral:sn6.14:4.5 [pli]
  …ddhassa paṭissutvā dissamānenapi kāyena [dhammaṁ] desesi, adissamānenapi kāyena dhammaṁ d…
urn:nabu:suttacentral:bv21:5.4 [pli]
  [dhammaṁ] desesi cakkhumā.
urn:nabu:suttacentral:bv8:7.2 [pli]
  [dhammaṁ] desesi cakkhumā;
3 hits (snippet shows the text as stored; matching is fold-aware)
$ bin/nabu define dhamma --dictionary wiktionary-pi --limit 1
…
dhamma [pli] — Wiktionary — Pali (kaikki.org extract) [attribution]  urn:nabu:dict:wiktionary-pi:dhamma:noun
  gloss: truth, righteousness
  etymon: ←(inherited) धर्म (dhárma) [sa] ←(inherited) *dʰármas [iir-pro] ←(inherited) *dʰer- [ine-pro]
…
```

In Tibetan the translators rendered it ཆོས (*chos*). The Kangyur's
lemmas are automatic — silver, not checked by hand — so the count below
is what a machine lemmatizer found:

```
$ bin/nabu search --lemma ཆོས --source derge-kangyur --count
80271 passages attest ཆོས (every attestation counted under the filters)
```

Narrowed to where ཆོས stands within three words of ཐོས་པའི, "heard",
the search reaches the dharmas a monk has heard and forgotten in the
Vinaya:

```
$ bin/nabu search --lemma ཆོས --near "ཐོས་པའི" --window 3 --source derge-kangyur --limit 3
urn:nabu:derge-kangyur:toh1-6:2.50a.1 [xct]
  …ག་འཚལ་བ་བཞིན་དུ་ཕྱོགས་ཀྱང་བསླད། བདག་གིས་[ཐོས་པའི]་[ཆོས་]རྣམས་ཀྱང་བསྐྱུད་པར་གྱུར་ལགས་ཏེ། དེ་ལ་བདག…
urn:nabu:derge-kangyur:toh1-6:2.309b.4 [xct]
  གྱུར་ཅིང་། །དམ་[ཆོས་]ཀྱང་ནི་སྟོན་མི་འགྱུར། །བདག་ཅག་ཇི་སྐད་[ཐོས་པའི]་ཆོས། །ཕན་ཚུན་ཡང་དག་གསལ་བྱས་ནས། །སངས་རྒྱ…
urn:nabu:derge-kangyur:toh1-17:3.265b.4 [xct]
  …ས་རྐོ་དང་། གྱ་ནོམ་སྣང་དང་། མཉམ་སྣང་དང་། [ཐོས་པའི]་སྡེ་དང་། [ཆོས་]ཀྱི་
3 hits (both terms bracketed; snippet shows the text as stored)
$ bin/nabu define ཆོས --dictionary wiktionary-bo --limit 1
…
ཆོས [bod] — Wiktionary — Tibetan (kaikki.org extract) [attribution]  urn:nabu:dict:wiktionary-bo:ཆོས:noun
  gloss: religion

1. religion
2. scripture, classic
3. (Buddhism) dharma
…
```

One sentence can be followed from canon to canon. In the first sermon,
the Dhammacakkappavattanasutta, the Buddha says that vision arose in him
"regarding teachings not learned before" — *dhammesu* in the plural.
SuttaCentral holds the Pāli and its English segment by segment:

```
$ bin/nabu show urn:nabu:suttacentral:sn56.11:5.1
urn:nabu:suttacentral:sn56.11:5.1 [pli]
  ‘Idaṁ dukkhaṁ ariyasaccan’ti me, bhikkhave, pubbe ananussutesu dhammesu cakkhuṁ udapādi, ñāṇaṁ udapādi, paññā udapādi, vijjā udapādi, āloko udapādi.
  document: urn:nabu:suttacentral:sn56.11 — Saṁyutta Nikāya 56.11 — 2. Dhammacakkappavattanavagga — Dhammacakkappavattanasutta
…
$ bin/nabu show urn:nabu:suttacentral:sn56.11-en:5.1
urn:nabu:suttacentral:sn56.11-en:5.1 [eng]
  ‘This is the noble truth of suffering.’ Such was the vision, knowledge, wisdom, realization, and light that arose in me regarding teachings not learned before from another.
…
```

The Tibetan phrase for "the dharmas I had not heard before", typed as a
search, finds the same sentence in the Kangyur — in the Vinaya and in
the Sūtra of the Wheel of Dharma (Toh 337); the trimmed hits add the
Sūtra on Going Forth and the Hundred Deeds:

```
$ bin/nabu search "ང་སྔོན་མ་ཐོས་པའི་ཆོས་རྣམས་ལ" --source derge-kangyur --limit 5
urn:nabu:derge-kangyur:toh1-17:4.42b.4 [xct]
  བཀའ་སྩལ་པ། དགེ་སློང་དག་[ང་སྔོན་མ་ཐོས་པའི་ཆོས་རྣམས་ལ]་འདི་ནི་སྡུག་བསྔལ་འཕགས་པའི་བདེན་པའོ་ཞེས་…
…
urn:nabu:derge-kangyur:toh337:275a.7 [xct]
  …་དགེ་སློང་རྣམས་ལ་བཀའ་སྩལ་པ། དགེ་སློང་དག་[ང་སྔོན་མ་ཐོས་པའི་ཆོས་རྣམས་ལ]། འདི་ནི་
…
5 hits (snippet shows the text as stored; matching is fold-aware)
```

And the *Aṣṭasāhasrikā*'s question has its Tibetan too — ཆོས་གང་གི་ཚིག་བླ་དགས་ལགས,
"of what dharma is it a designation?":

```
$ bin/nabu show urn:nabu:derge-kangyur:toh12:33.2b.4
urn:nabu:derge-kangyur:toh12:33.2b.4 [xct]
  འདས་འདི་ལྟ་སྟེ་བྱང་ཆུབ་སེམས་དཔའ་ཞེས་བགྱི་བ་འདི་ཆོས་གང་གི་ཚིག་བླ་དགས་ལགས། བཅོམ་ལྡན་འདས་འདི་ལྟ་སྟེ་བྱང་ཆུབ་སེམས་དཔའ་ཞེས་བགྱི་བའི་ཆོས་དེ་བདག་གིས་ཡང་དག་པར་རྗེས་སུ་མ་མཐོང་ངོ་། །བཅོམ་ལྡན་འདས་འདི་ལྟ་སྟེ་ཤེས་རབ་ཀྱི་ཕ་རོལ་ཏུ་ཕྱིན་
  document: urn:nabu:derge-kangyur:toh12 — The Perfection of Wisdom in Eight Thousand Lines (sher phyin brgyad stong pa)
  source: derge-kangyur   license: open   sequence: 14   revision: 1
…
```

To be plain about what this is: the library finds these pairs by
search; it does not align them. Only the Pāli and its English are paired
upstream. The Sanskrit, Pāli and Tibetan versions of one sentence are
found by typing each one's own words, and the reader judges the match.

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
license classes, and lect filters above.

## If your field is not here

These walk-throughs sample the disciplines the library serves; they are not
the whole of it. The desk index at [Research desks]({{ '/axis/' | relative_url }})
covers all {{ census.desks }} — the Koreanist, the Iranologist, the
Mongolist and the Americanist among those with no walk-through above —
each with its own
member shelves, instruments and CLI recipes.
