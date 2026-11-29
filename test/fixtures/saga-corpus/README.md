# Saga Corpus fixtures — The Saga Corpus (Fornritin), CLARIN-IS 2018

Retrieved 2026-11-29 from the CLARIN-IS item
http://hdl.handle.net/20.500.12537/32 (Sigrún Helgadóttir, Starkaður
Barkarson; the Árni Magnússon Institute for Icelandic Studies; issued
2018-06-01), bitstream "Saga Corpus.zip" —
https://repository.clarin.is/repository/xmlui/bitstream/handle/20.500.12537/32/Saga%20Corpus.zip?sequence=1&isAllowed=y
— 9,599,684 bytes, MD5 `79cd702887219a36d150f743396b5fb2` (as the record
states), sha256
`8f148ce4ccf9991b633322b9c681079d46dd524e0ef350af1bafd13667fa50ce`.
Licence: the record's "Creative Commons - Attribution 4.0 International
(CC BY 4.0)" (the file headers say CC BY 3.0, the corpus header CC BY-SA
3.0) — attribution.

The texts' spelling is normalized to MODERN Icelandic and some
inflectional endings are changed to modern forms (the deposit says so).

## Upstream's delivery grains

The item serves two bitstreams: the zip, and `saga_corpus_metadata.zip`
(one xlsx text list — not fetched; the same titles ride every file
header). The zip has one top directory, `Saga Corpus/`, holding 50 files:

| grain | what it is | the adapter |
|---|---|---|
| `F<2 chars>.xml` (49) | one text: `<mimDoc id>`, a teiHeader (title, idno, licence, the source edition), `<body>` of div1 part → div2 chapter → p → s → `<w lemma type>` / `<c type="punctuation">` | **taken — one document per file, one passage per sentence** |
| `sagHdr.xml` | the corpus header: project description, tagset legend, no text | **rejected** — skipped by rule |

Reconciliation against upstream (dry parse of the whole zip): 49 files →
49 documents ("This corpus contains 49 texts … each text in one file"),
101,359 sentences → 101,308 passages (51 punctuation-only sentences mint
none), 1,511,275 words (the record's size) all lemmatized; 1 skipped by
rule, 0 unrecognized.

## The trimmed files

`release/` is the workdir the tests run against — the zip's top
directory, as the fetch maps it (this README and manifest.yml sit outside
it). Each text keeps its teiHeader byte-for-byte and the listed sentences
(part ordinal, chapter n, p n, s n) whole; every other sentence, and the
paragraphs/chapters left empty, are cut.

| fixture | sentences kept | why |
|---|---|---|
| `F0T.xml` (Jökuls þáttur Búasonar) | 1.1.1.1, 1.1.1.2, 1.1.3.1 | « » quotation punctuation |
| `F0K.xml` (Gunnlaugs saga ormstungu) | 1.Formáli.1.1, 1.1.1.1 | the non-numeric chapter label "Formáli" |
| `F1G.xml` (Landnámabók - Sturlubók) | 1.123.1.7, 1.123.1.8, 1.179_2.1.1 | a punctuation-only sentence (".."), the "179_2" chapter label, ( ) and ; punctuation |
| `F1E.xml` (Heimskringla) | 1.1.1.1, 2.1.1.1 | two named parts (the Jöfraskinna and Frísbók prologues — the first two div1, so the ordinals are upstream's); the one header naming an author |

## The rejected-grain specimen

- `release/sagHdr.xml` — the corpus header with its fileDesc and
  profileDesc (the licence statement, the 41-texts description) and the
  140 KB encodingDesc dropped. Counted in `discovery_skips` (skipped by
  rule, with a note), never parsed.

## Re-cutting

Download the zip, check its sha256, unzip, and keep the listed sentences
of each file with its whole header (removing every other `<s>` and the
`<p>`/`<div2>` left without one), and sagHdr.xml without its encodingDesc.
