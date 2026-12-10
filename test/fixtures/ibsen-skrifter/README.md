# ibsen-skrifter fixtures (Henrik Ibsens skrifter, CC BY-NC 4.0)

`Corpus.zip` — a TRIMMED-REAL re-pack (retrieved 2026-12-10) of the
edition's main-text archive `Corpus.zip` (4,359,791 bytes, sha256
`3c802e969a7d6021e12797e614eb613d4e088df2b457585d51afc784db99582f`;
54 entries: `Corpus/Drama/` 38 files, `Corpus/Letters/` 4,
`Corpus/Poems/` 1, `Corpus/.DS_Store`, four directory entries and six
`__MACOSX/` AppleDouble members). The edition: *Henrik Ibsens skrifter*,
Centre for Ibsen Studies, University of Oslo — https://www.ibsen.uio.no/;
the whole digital edition is public on DataverseNO,
https://doi.org/10.18710/475UNT.

Licence: the edition's home page, under "Lisens" (read 2026-12-10):
"Ibsens tekster: CC BY-NC 4.0"; every file's header carries "© cc by-nc
4.0". CC BY-NC permits redistribution for non-commercial use with
credit — credit: Henrik Ibsens skrifter, Universitetet i Oslo — so the
sample sits in the public tree like the other `nc` fixtures
(suda-translations, gretil, dprr).

## Delivery grains (census of the full archive, 2026-12-10)

| grain | count | taken? |
|---|---|---|
| play file `Corpus/Drama/<id>ht.xml` | 38 | YES — one document per file (early versions are their own files) |
| letters file `Corpus/Letters/B<years>ht.xml` | 4 | container — each `<text rend="letter" corresp="<id>">` is one document (2,428 letters) |
| poems file `Corpus/Poems/Diktht.xml` | 1 | container — each poem (`<div type="poem">`, serial instalments folded by `@corresp`) is one document (262 poems) |
| macOS furniture: `__MACOSX/…` AppleDouble members, `Corpus/.DS_Store` | 7 | no — skipped by rule (counted in discovery skips) |
| directory entries | 4 | no — not files |
| inside the poems file: the collections' contents tables, the title and first-line registers | — | no — the editors' apparatus, never a passage |

## What is here

Every member is a real file of the archive cut down with Nokogiri
(elements removed whole, nothing rewritten; the serializer re-emits the
kept XML), then re-zipped with fixed dates:
`TZ=UTC zip -X -r Corpus.zip Corpus __MACOSX`.

- `Corpus/Drama/Noht.xml` — *Norma* (1851): the full header and the
  first of its two serial instalments (title page, preface, cast list
  with Ibsen's footnote, act 1 in verse and prose); the second
  instalment (`<text xml:id="No1851-10">`, acts 2–3) removed.
- `Corpus/Letters/B1844-1871ht.xml` — the first four letters of the
  1844–1871 file (an envelope, a postscript, a visiting card, a letter
  with the editors' gap and supplied letters) and the first letter
  dated by a notBefore/notAfter window (`Budat1850-51CE`); the header's
  witness descriptions and hand notes cut to those five.
- `Corpus/Poems/Diktht.xml` — five poems in four collections:
  *Resignation* in the 1850 fair copy *Blandede Digtninger* (dated by
  the manuscript's docDate through its msItem) and in its first print
  (1892), *Svanen* (1851), the two-instalment *En Løverdagsaften i
  Hardanger* (1851), and *Spillemænd* from *Digte* (1871, dated by the
  collection imprint); the contents tables and registers cut to those
  rows, the header's witnesses to those poems.
- `__MACOSX/Corpus/Drama/._KKht.xml` — the rejected macOS grain (163
  bytes, verbatim).

Trimming recipe: extract the archive into an empty directory; remove
`<text xml:id="No1851-10">` from Noht.xml; in Diktht.xml remove every
collection without a kept poem, every other poem (with its now-empty
serial `<text>` wrapper), contents and register rows not pointing at a
kept poem, and header witnesses not keyed to one; in B1844-1871ht.xml
remove every `<text>` of the group but the five letters and every header
witness whose `HIS:letterinfo` names another letter.
