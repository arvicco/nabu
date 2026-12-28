{% assign census = site.data.census -%}
### For the classicist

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
  οὐ γὰρ ἐν τῇ ἐπινοίᾳ τῇ ⟪λόγος⟫ ἐστὶν ἡ ⟪θεός⟫, οὐ -δὲ ἐν τῇ θεὸς ἡ λόγος.
urn:nabu:glaux:2042-005:1090947 [grc]
  …τηρήκαμεν ἐξετάζοντες τί διαφέρει τὸ" ὁ ⟪θεός⟫" τοῦ" θεός" καὶ" ὁ ⟪λόγος⟫" τοῦ" λόγος".
urn:cts:greekLit:tlg2934.tlg007.cllg-grc1:73 [grc]
  Εἰ ὁ ⟪θεὸς⟫ ⟪λόγος⟫ καὶ ὁ πατὴρ κατά τί εἰσι δύο, ἡ δὲ σὰρξ…
3 hits (both terms marked; snippet shows the text as stored)
```

The first two hits are Origen's commentary on John, weighing ὁ θεός
against θεός and ὁ λόγος against λόγος — read here in GLAUx's
machine-lemmatized edition of the canon — and the third is John of
Damascus *Against the Jacobites*: the prologue's two words followed
across six centuries of argument about them, in a single query over
every Greek shelf.

### For the Latinist, across a millennium and three tiers

*Shared with the [Romance desk]({{ '/axis/romance/' | relative_url }}) — live run of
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
  …mino quoniam bonus: quoniam in aeternum ⟪misericordia⟫ ejus. Confitemini Deo deorum: quoniam i…
urn:nabu:corpus-corporum:9349:d142.p1 [lat]
  …mino quoniam bonus, quoniam in aeternum ⟪misericordia⟫ ejus. Confitemini Deo deorum, quoniam i…
```

### For the Byzantinist

*Live run of 27 November 2026.*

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
  Ὥσπερ ⟪ξενοὶ⟫ ⟪χαίρουσιν⟫ ἰδεῖν | ⟪πατρίδα⟫·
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
