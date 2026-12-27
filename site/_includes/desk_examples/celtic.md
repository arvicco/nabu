### For the Celticist

*Live run of 26 December 2026.*

One word followed across the Celtic record: bread. The Old Cornish
glossary of about 1100, the *Vocabularium Cornicum*, answers by its
Cornish headword and gives the Latin it glosses:

```
$ bin/nabu define bara --lang oco
bara [oco] — Vocabularium Cornicum — the Latin–Old Cornish glossary (c. 1100), the word list of Campanile's edition [attribution]  urn:nabu:dict:vocabularium-cornicum:58
  gloss: panis

bara — Latin panis
Vocabularium Cornicum 854 (Campanile's numbering)
passage: urn:nabu:kw-wikisource:8133:58
```

The Old Irish word is *bairgen*. The dictionary card carries its
Proto-Celtic etymon, and one search over the desk finds it in the early
Irish glossaries and in the Würzburg glosses on the Pauline epistles:

```
$ bin/nabu define bairgen --lang sga
bairgen [sga] — Wiktionary — Old Irish (kaikki.org extract) [attribution]  urn:nabu:dict:wiktionary-sga:bairgen:noun
  gloss: bread
  etymon: ←(inherited) *baragenā [cel-pro]
…
$ bin/nabu search bairgen --axis celtic
…
urn:nabu:early-irish-glossaries:Irsan:45 [sga]  · Old Irish · ≥ 600 CE (composition) · lexical/glossary · attribution
  [Bairgen] a nomine bargos .i. saturitas.
…
urn:nabu:wurzburg-glosses:6b:10 [sga]  · Old Irish · 700–800 CE (artifact) · scholarly/commentary · Ireland (?) · attribution
  .i. [bairgen] tantum etis ferr són lessom ut fuit dán…
```

The glossator's Irish runs into his Latin in the same line: "bread only,
that he thinks better, as Daniel and the three youths did".

In Middle Welsh the word is *bara* again. The Book of the Anchorite of
Llanddewi Brefi, written in 1346, has it in its exposition of the Lord's
Prayer and in the Life of St David, who ate nothing but bread and water:

```
$ bin/nabu search bara --source llyfr-ancr --limit 4
urn:nabu:llyfr-ancr:pader:utt-61 [wlm]  · Middle Welsh · 1346 CE (artifact) · exegesis · Llanddewi Brefi · attribution
  Dyro ti yn [bara] peunydyawl .
urn:nabu:llyfr-ancr:dewi:utt-228 [wlm]  · Middle Welsh · 1346 CE (artifact) · hagiography/vita · Llanddewi Brefi · attribution
  Ac yna y kymerth dewi y [bara] gwennwynic
urn:nabu:llyfr-ancr:lucidar:utt-676 [wlm]  · Middle Welsh · 1346 CE (artifact) · theology/erotapokriseis · Llanddewi Brefi · attribution
  na rodwchwi y [bara] benndigeit y r kwn .
urn:nabu:llyfr-ancr:dewi:utt-48 [wlm]  · Middle Welsh · 1346 CE (artifact) · hagiography/vita · Llanddewi Brefi · attribution
  Ac ny lewas dewi vwyt namyn [bara] a dwfuyr .
4 hits (snippet shows the text as stored; matching is fold-aware)
$ bin/nabu define bara --lang cy
5 entries in 4 dictionaries:
  gpc            bara  bread
  wiktionary-cy  bara  bread  (2 entries)
…
```

The oldest layer is Gaulish, on stone. *ieuru*, "dedicated", is a
search over the Gaulish inscriptions of RIIG, and the dedication of
Martialis son of Dannotalos to the god Ucuetis, from Mont-Auxois
(ancient Alesia), opens whole, each line held once for every reading the
corpus records:

```
$ bin/nabu search ieuru --source riig --count
32 passages match (every match counted under the filters)
$ bin/nabu show urn:nabu:riig:cdo-01-19
urn:nabu:riig:cdo-01-19 — Cartouche de Martialis [xtg-Latn]
  source: riig   license: attribution   revision: 1
  date: 51–100 CE · Mont-Auxois
  …
  passages (54):
    :MLE-a:1  martialis dannotali
    :MLE-a:2  ieuru ucuete sosin
    :MLE-a:3  celicnon ❦ etic
    :MLE-a:4  gobedbi dugiíonti ío
    :MLE-a:5  ucuetin
    :MLE-a:6  in
    :EDZ-a:1  martialis dannotali
…
```

The desk also holds, for private research and not quoted here, the
Corpus of Electronic Texts (CELT), the Welsh prose manuscripts of
1300–1425, the Bardic Poetry Database and the poems of Guto'r Glyn;
`nabu search` reaches them on a box that holds them, and `nabu list
--axis celtic` gives every shelf with its licence.
