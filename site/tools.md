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
Nabu is operated from the command line (`bin/nabu`), and everything the
command line can do for a reader, a connected AI assistant can do in
conversation through the built-in read-only MCP server — see
[Ask your model](#ask-your-model) below. The commands are grouped by
scholarly task; every pasted example is a real command with output from
live runs (trims marked with …).

## Finding text

**Full-text search** (`nabu search QUERY`) runs over the whole corpus
({{ census.passages_display }} passages, {{ census.as_of }}) with
per-language orthographic folding: unaccented μηνιν finds μῆνιν; *iuvenis*,
*juvenis*, and *iuuenis* all resolve; Old English æ/þ/ð and cuneiform
determinatives are handled analogously. Results can be filtered by
language, license class, and — where documents are dated and placed — by
historical year and provenance:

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
manuscript), composition, edition, or the visibly-flagged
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
board).

**Chinese, Japanese and Korean text** searches first-class (September
2026): the classical Sinitic shelves — the Chinese canons, the Korean
state records, the Japanese library — write without word boundaries, so
the library maintains a dedicated character-pair index over those
shelves (twenty sources as of October 2026). A query in Han characters or kana
(`nabu search 六龍`) matches exact character sequences at full speed,
composing with every filter below; no segmentation is guessed, ever.

**Stage-aware search** (`search --lect LECT-ID`, August 2026, with the
optional [nabu-lects](https://arvicco.github.io/nabu-lects) registry
synced) filters hits by *historical stage* rather than bare code:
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
expands into an OR over its OSL reading values, each hit bracketing the
value that matched:

```
$ bin/nabu search --sign 𒊬 --lang sux --limit 3
sign: 𒊬  SAR — 26 reading values: e₁₄ kiri₆ ma₄ mu₂ mud₆ … and 14 more
urn:nabu:etcsl:0.2.06:31 [sux]
  cubur-e cu [mu2]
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
  οὐ γὰρ ἐν τῇ ἐπινοίᾳ τῇ [λόγος] ἐστὶν ἡ [θεός], οὐ -δὲ ἐν τῇ θεὸς ἡ λόγος.
urn:nabu:glaux:2042-005:1090947 [grc]
  …τηρήκαμεν ἐξετάζοντες τί διαφέρει τὸ" ὁ [θεός]" τοῦ" θεός" καὶ" ὁ [λόγος]" τοῦ" λόγος".
urn:cts:greekLit:tlg2934.tlg007.cllg-grc1:73 [grc]
  Εἰ ὁ [θεὸς] [λόγος] καὶ ὁ πατὴρ κατά τί εἰσι δύο, ἡ δὲ σὰρξ…
3 hits (both terms bracketed; snippet shows the text as stored)
```

(live run of 24 December 2026) — Origen's commentary on John weighing
ὁ θεός against θεός, then John of Damascus *Against the Jacobites*.

**Counting** (`search QUERY --count`) prints the exact number of
matching passages under every active filter, never a sample, so a
frequency claim rests on a count rather than on a page of hits:

```
$ bin/nabu search manibus --lang lat --count
242978 passages match (every match counted under the filters)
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
  translation: …Bilge Kağan ilinde yazdırdım. Ben Bilge [Tonyukuk].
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
  et fremitum patulis sub naribus edit ad [arma],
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
  μαρτυροι. [ανδρα μοι εν]νεπε μουσα πολυτρο
urn:nabu:elephantine:016317:concave.6 [grc]
  μαρτυροι. [ανδρα μοι εν]νεπε μουσα πολυτρο-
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
**{{ census.gold_lemmas_m }} million gold annotations** in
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
gold morphology, and where a corpus glosses its words, `--gloss WORD`
keeps the attestations whose gloss carries the word — the Hebrew מלך
where the gloss says *king*:

```
$ bin/nabu search --lemma מֶלֶךְ --gloss king --source bhsa --limit 1
urn:nabu:bhsa:1chr:1.43 [hbo]  מלך → מְּלָכִ֗ים, מָלְכוּ֙, מְלָךְ, מֶ֖לֶךְ  (…)  ‘king; be king’
  וְאֵלֶּה הַמְּלָכִים אֲשֶׁר מָלְכוּ בְּאֶרֶץ אֱדֹום לִפְנֵי מְלָךְ־מֶלֶךְ לִבְנֵי יִשְׂרָאֵ…
1 hit (exact lemma match; text is pristine)
```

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
the kind of date it is. The same rollups serve `nabu lang CODE --curve`
(a language's attestation curve across the centuries) and
`nabu lang --mixing` (the multilingual-documents census) — the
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
provenance trail. `--random` pulls something off a shelf; `--parallel`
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
`nabu language --list` prints the held languages.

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
```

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

**Vocabulary profiling** (`nabu vocab URN`) computes a lemma-frequency
profile of a document or range against the gold-lemma corpus: distinctive
vocabulary by log-odds (Caesar surfaces *legio* and *proelium*; Cicero's
*De officiis* surfaces *officium*, *honestas*, *decorum*) and the
in-document hapax legomena. With `--by-century` it plots the shape of the
dated corpus, or one word's fortunes, across historical centuries:

```
$ bin/nabu vocab --by-century 'στρατηγ*' --lang grc
```

peaks in the second century CE.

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
  Iliad 1.1 returns Galen, Aristotle's *Ars Rhetorica*, and Sextus
  Empiricus (seven loci) sharing μῆνιν ἄειδε, each with the matched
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

## Stewardship

**Silver dates** (`nabu silver-dates`, October 2026) give
machine-suggested datings the same honest home machine lemmas have: a
local shelf written only through its gateway, projected into the
timeline as visibly-flagged *silver* rows only when you choose to
project them — never mixed into any surface that promises upstream dates, and
outranked by any upstream date wherever one exists.

**Lect rulings** (`nabu lect …`, added 4 August 2026) manage the layer beneath language
codes: which historical stage of a language a document actually
attests, in [nabu-lects](https://arvicco.github.io/nabu-lects)
identifiers (`lat:med`, `akk:ob`, `grc:koi`). Hand rulings are kept as
plain YAML among your own settings (`local/config/lect_rulings.yml`),
which backups carry; the journal the tools read is derived from them
and the rules at every rebuild. Assignments come at three grains: `lect assign URN LECT` records a
single ruling; `lect apply-rules` compiles the ratified facet rules
(a CDLI period label, an AES corpus slice, a DCS Vedic school tag
names the stage of every document carrying it); `lect infer-dates`
assigns a stage when a document's date interval sits inside exactly
one stage band — containment, never overlap, so an inscription dated
across a stage boundary stays honestly unstaged. Both batch commands
render a full census under `--dry-run` before anything is written,
re-runs supersede only their own rows, and a hand ruling is never
overwritten by a rule. `lect check-dates` audits the reverse
direction: assignments whose document dates contradict the assigned
stage's band. The resolved lect is materialized as an ordinary
document facet, so `show` prints it, `search --lect` filters by it,
and the `language` card's stage ladder counts by it.

```
$ bin/nabu lect assign urn:nabu:perseus-latin:phi0119.phi001 lat:arch --note "Plautus"
$ bin/nabu lect apply-rules --dry-run
$ bin/nabu lect infer-dates --source edh --dry-run
$ bin/nabu lect check-dates
```

**Enrichment campaigns** (`nabu embed`, `nabu lemma-enrich`) are the two
long runs you start yourself to grow the layers above: `nabu embed` builds
and incrementally maintains the semantic-vector store behind
`search --similar`, and `nabu lemma-enrich` runs the local lemmatizer
over a language's uncovered passages to grow the silver tier. Both are
census-first (an honest count and time estimate before anything runs),
resumable at fine grain, and fully on-box; their tool stacks install
with one idempotent command each (`rake tools:embed`,
`rake tools:stanza[la]`). The plain-language write-ups:
[embed.md](https://github.com/arvicco/nabu/blob/main/docs/embed.md) ·
[lemma-enrichment.md](https://github.com/arvicco/nabu/blob/main/docs/lemma-enrichment.md).

**Ingest** (`nabu ingest FILE...`) files your own material — scanned
grammars, offprints, reading notes — into the local library shelf: the
file is copied in (never moved), metadata candidates are derived
mechanically (PDF metadata, filename heuristics, sha256) and confirmed
interactively, with AI assistance (`--assist` pipes a brief to any
suggester command and prefills the prompts), or scripted (`--yes` plus
flags); the shelf then syncs and the new urn is printed. The command
also accepts http(s) URLs, downloading first (redirects followed) and
recording the given address in the manifest. Everything on
this shelf defaults to the `research_private` license class — catalogued
and searchable locally, never served or redistributed. The same command
scaffolds a language dossier (`ingest --shelf language CODE`) or a
source dossier (`ingest --shelf source SLUG`).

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
Assyriologist, the Sinologist. A
source wears every desk it serves, and four surfaces read those tags:
`nabu enable NAME` puts a desk's shelves in this box's profile (the first-time
step — `sync` acquires only enabled sources), `nabu list --axis NAME` groups
the census under a desk, `nabu search --axis NAME` scopes a query to a desk's
shelves (the multi-source generalization of `--source`), `nabu sync NAME`
syncs a desk's enabled members, and `nabu axis NAME` prints the desk card —
members, live holdings, and gold coverage. Each desk's own page collects its
shelves, instruments, CLI recipes and terminal setup.

```
$ bin/nabu axis celtic
$ bin/nabu search μηνιν --axis celtic
```

**Owner notes** (`nabu note URN [TEXT]`) record your own annotations —
scholia of one's own — against any citable URN the corpus knows:
documents, passages, ranges, or dictionary entries. The URN is resolved
against the catalog before anything is written; the notes live as plain
YAML on a local shelf, render wherever the target is shown (`show`,
`define`, `links`), and are served to AI clients under the same
withholding rules as their targets. A bare `nabu note URN` reads back
what you said; `--list` enumerates.

```
$ bin/nabu note urn:nabu:ccmh:mar:mt "Collate against Jagić 1883 before citing."
```

The commands that keep the collection itself in order — syncing,
health checks, rebuilds, backups, moving the library to another
machine — are gathered under [Maintenance](#maintenance) below.

These instruments read best in use. The
[Examples]({{ '/examples/' | relative_url }}) put them in the hands of a
classicist, a papyrologist, an assyriologist and others — real sessions, end
to end — and each [research desk]({{ '/axis/' | relative_url }}) then gathers
the commands, shelves and terminal setup for one field.

## Maintenance

This section is for whoever runs a copy of the library. Each task is
one command, run from the checkout; the full runbook — schedules, what
each failure means, every flag — is the repository's
[operations runbook](https://github.com/arvicco/nabu/blob/main/docs/ops.md).

**Moving the whole library to another machine** goes on a carried
drive. On the machine that holds the library, with the drive plugged
in:

```
$ bin/nabu reconstruct backupset --whole --export /Volumes/Drive/nabu
```

It checks the drive first — a path that is not on a mounted drive, or
a drive without room, is refused in one line before anything is
copied — then copies every source, your own shelves and settings, the
semantic-search vectors and your working notes, and writes beside them
a record of every byte copied. One progress line shows the path, the
bytes done of the total, the rate and the time left; for a large
library this is hours. It ends by naming the folder it wrote and the
command for the other machine. On the new machine, in a fresh clone of
the repository with `bundle install` done and the drive plugged in:

```
$ bin/nabu reconstruct receive
```

No path is needed: it finds the copy on the mounted drive and names it
in its first line (when the drives hold more than one copy it lists
them and asks for one, e.g. `bin/nabu reconstruct receive
/Volumes/Drive/nabu`). It checks the drive's copy against the record,
copies it in, checks the copy again, and prints the three commands that remain — the tool
install, the rebuild, and a final verify against the record — without
running them. It stops with one line at the first problem: a checkout
that already holds a library, a disk without room for the copy and the
rebuild after it, a file that does not match its record. Interrupted,
run it again and it continues. No source is fetched again on the new
machine. The full procedure is §9b of the
[operations runbook](https://github.com/arvicco/nabu/blob/main/docs/ops.md); the design is the
[Reconstruction Book](https://github.com/arvicco/nabu/blob/main/docs/reconstruction.md).

**Moving only some sources** is the same pair, narrowed with `--scope`
(source names or a desk, comma-separated): `reconstruct backupset
--scope SLUG --export /Volumes/Drive/nabu` on one machine, `reconstruct
receive --scope SLUG` on the other (it finds the copy of that scope on
the mounted drive). The receive enables the sources and prints
the command that loads each one (`bin/nabu runs start load SLUG`). A
paced crawl carries on from the point the copy reached; never run the
same crawl on both machines at once.

**Backup, and proving it restores.** `bin/nabu backup` copies the
permanent folders — the fetched sources with their attic of
upstream-deleted files, the configuration, your own shelves and the run
history — to the external drive named in `local/config/settings.yml`
(or `--to PATH`), one line per folder and a summary. When the drive is
not mounted it refuses with exit 1 rather than fill the internal disk.
The derived database is never backed up (a restore rebuilds it); the
semantic-search vectors, which no rebuild makes, live with your own
shelves and are carried with them.

```
$ bundle exec rake ops:drill
```

proves the backup restores by doing it — back up, restore into a
scratch folder, rebuild, verify, replay known queries — and ends
`RESTORABLE` or `NOT RESTORABLE`. It rebuilds the whole library, so it
takes hours. The fresh-machine steps are the
[restore guide](https://github.com/arvicco/nabu/blob/main/docs/restore.md).

**Keeping sources current.** `bin/nabu sync SOURCE` fetches a source
and loads it; a desk name syncs the desk's enabled sources, and `--all`
every enabled source on an automatic schedule. A sync never deletes:
files upstream removed are kept in the source's attic and their
documents marked withdrawn, and a sync that would withdraw more than a
fifth of a source stops before changing anything. `bin/nabu status
--remote` first asks every upstream whether it has changed, so a sync is
a choice made with the reason in view. On a new machine,
`bin/nabu quickstart` syncs a starter shelf (four sources, about
690 MB) and prints the first commands to try. The cadence — a nightly
backup and verify, a weekly sync and health check — ships as macOS
launchd templates in `ops/launchd/`, installed by hand when wanted
(runbook §1–§4).

**Rebuilding the derived database.** Everything under `db/` is derived
from the fetched sources and the settings. `bin/nabu rebuild`
regenerates it from scratch (a second rebuild of the same sources
reproduces the passages byte for byte, by test) — hours on a large
library — after first
printing its price: the time summed from earlier runs, the disk space it
needs against what is free, and any other process writing to the
library. A disk shortfall or a running writer refuses before anything is
deleted; `bin/nabu rebuild --dry-run` prints the price and changes
nothing. `bin/nabu rebuild --incremental` keeps the database and redoes
only the sources that changed; `--incremental --dry-run` lists them, one
`clean` or `dirty` line per source. A change to the shared parsing code
marks every source dirty, which makes the incremental as long as a full
rebuild.

**Checking health.** `bin/nabu status` prints one line per source:
what is held and its last sync, flagging only what needs a look.
`bin/nabu health` reads the run history and checks a set of invariants
— failed or partial loads, quarantine jumps, a known query that stopped
answering — and prints the findings only, with exit 1 on a serious one.
`bin/nabu verify` re-parses every fetched file and compares it with
what the database recorded, the check against disk rot and tampering;
it reads every source, so it runs long, and lists any mismatch with
exit 1. `bin/nabu index doctor` reports the search index: its segment
counts against the engine's limit, and which state of each source the
index serves. `bin/nabu reconstruct verify` probes the whole library
against the published census — counts, every source present, one search
probe per source.

**What is running.** Long jobs — paced crawls of slow sources, loads,
rebuilds, index work, the enrichment runs — each keep a run card.
`bin/nabu runs` lists them, live first: state, duration, who started
it, exit status; a run whose process vanished reads `died`, one past
twice its announced time `overrun`. `bin/nabu runs roster` shows every
paced crawl — held, remaining, what is not yet loaded, and the command
to start or stop it. `bin/nabu runs start crawl SLUG` detaches a crawl
that outlives the terminal and loads what it fetched by itself;
`bin/nabu runs stop ID` stops a run; `bin/nabu runs watch` prints a line
whenever a run changes state.

**Installing the external tools.** Semantic search and machine
lemmatization run on local Python tools, each installed by one rake
task that is safe to repeat: `bundle exec rake tools:embed` (semantic
search), `bundle exec rake "tools:stanza[la]"` (the lemmatizer, one
language per run), `bundle exec rake tools:hooks` (the repository's git
hooks), and `bundle exec rake tools:status` to see what is installed
where. There is no other install route — never a list of shell steps to
follow by hand.
