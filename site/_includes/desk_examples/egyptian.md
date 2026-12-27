### For the Egyptologist

*Live run of 11 December 2026.*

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
  ⟪jmj-rꜣ⟫ ⟪ḫtmt⟫ ⟪jj-ẖr-nfrt⟫
urn:nabu:pnm:597:21780 [egy]
  ⟪jmj-rꜣ⟫ ⟪ḫtmt⟫ ⟪jj-ẖr-nfrt⟫
…
urn:nabu:pnm:192:7665 [egy]
  jrj-pꜥt; ḥꜣtj-ꜥ; ḫtmw-bjtj; smr-wꜥtj; ⟪jmj-rꜣ⟫ prwj nbw; ⟪jmj-rꜣ⟫ prwj-ḥḏ; ḥrj-sštꜣ n md…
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
  …ⲁⲛⲟⲕ ϫⲉϣⲁⲣⲉ|ⲟⲩⲟⲉⲓ ϣⲱⲡⲉ ⲛϯϣⲟⲟⲡ ⲁⲛ | ⲧϭⲓϫ ⟪ⲛⲁⲧⲁⲕⲟ⟫ ⲡⲉⲥϩⲁⲓ̈ | ⲛⲁⲙⲟⲩⲛ ⲉⲃⲟⲗ. |(35) ⲁⲩⲱ ⲛⲧϥϫⲱⲕ…
```
