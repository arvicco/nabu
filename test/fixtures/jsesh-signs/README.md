# JSesh sign descriptions fixture — signs_description.xml

Retrieved 2026-11-29 from
https://raw.githubusercontent.com/rosmord/jsesh/f463cdd61bc4066e2fe8960cda9a2ec1fa74ee5e/jsesh/src/main/resources/jsesh/glyphs/resources/signs_description.xml
(the commit that last changed the file, 2026-10-27; byte-identical at master
969897c6, 2026-11-27): 1,729,415 bytes, sha256
`4701c34ee0012c50b0a291027c0ed48b4389404a4cb92a81808fcc4d4c85d8cd`.
Licence (https://github.com/rosmord/jsesh/blob/master/README.md): "the file
`jsesh/src/main/resources/jsesh/glyphs/resources/signs_description.xml` is
licensed under [CC-BY](https://creativecommons.org/licenses/by/4.0/)." —
attribution. The rest of the repository (code CeCILL-C, fonts under
Serge J.-P. Thomas's own terms) is never fetched.

## Upstream's delivery grains

| grain | what it is | the adapter |
|---|---|---|
| `signs_description.xml` | the whole sign description file: `<sign>` records (variantOf, contains, hasTransliteration, hasTag, signDescription) then the `<tagCategory>`/`<tagLabel>` taxonomy | **taken — the module's one file, read by the `Nabu::JseshSigns` seam** |
| `sign_description.dtd` | the DTD the file names, beside it in the repository | not fetched — a validation grammar, no data |

No per-sign pages, no index, no release asset: the repository file is the
only delivery. A feature module mints no documents, so there is no
document-grain reconciliation; the whole-file dry parse (2026-11-29) holds
all 6,800 `<sign>` elements, 2,954 variantOf, 5,017 contains, 2,630
transliterations, 14,702 hasTag (14,628 distinct per sign), 519
signDescription (16 empty, 503 notes on 502 signs).

## The trimmed file

`signs_description.xml` keeps the XML declaration, the DOCTYPE line and the
`<signs>` root, and of the records only these, each byte-verbatim and in
file order:

| sign | why |
|---|---|
| A1 | a long bibliographic note in JSesh markup; two ideogram values (keyboard, palette); base of variants A1A/A1B; part of A77 |
| A1A, A1B | variantOf A1 (linguistic partial / full) — JSesh-only codes Unicode never encoded |
| A5 | contains Aa5 and O38; variantOf A4 |
| A77 | contains H6 and A1 (the inverse part_of of A1) |
| G5 | the falcon — joins the unikemet fixture's U+13143 |
| G43, G43A, Z7 | G43 variantOf Z7 (linguistic full); G43A variantOf G43 |
| N35 | two phonogram values; joins the unikemet fixture's U+13216 |
| N46, N46A | N46 joins the unikemet fixture's U+13EC7; N46A a palette value |
| G1000 | an extended code outside the Gardiner shape: four digits; contains and variantOf G43 |
| US1Z100EXT | an extended code: the US-prefixed Unicode-proposal shape; variantOf N35, D35, O34 |
| Aa13VARA | an extended code: an upper-case VARA suffix on a plain Gardiner code |
| nTrw, nn | extended codes: lower-case MdC words used as sign codes (one keyboard value each) |

and of the taxonomy the `<tagCategory>`/`<tagLabel>` lines for the tags
falcon, quail and seated.

## Re-cutting

Download the pinned URL, check its sha256, and keep the `<sign>…</sign>`
blocks for the codes above (the five extended codes added 2026-11-30 from the
same pinned file) plus the three tags' taxonomy lines (beware the
five self-closing `<sign …/>` records when cutting by line).
