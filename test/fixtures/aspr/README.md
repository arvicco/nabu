# ASPR fixture (P12-2)

One trimmed real TEI-P5 file of **OTA 3009**, the complete Anglo-Saxon
Poetic Records (Krapp & Dobbie, Columbia UP 1931–1953; machine-readable
version Gregory Ray Hidley, deposited O. D. Macrae-Gibson 1993) — the entire
canonical Old English poetry corpus as a single 2.2 MB TEI file — as served
today by the Oxford LLDS repository, plus the same trim of the copy fetched
from the old Oxford Text Archive host.

## Provenance

- **URL (DSpace bitstream, no auth):**
  https://llds.ling-phil.ox.ac.uk/llds/xmlui/bitstream/handle/20.500.14106/3009/3009.xml
- **Record page:** https://llds.ling-phil.ox.ac.uk/llds/xmlui/handle/20.500.14106/3009
- **Retrieved:** 2026-12-13 (server ignores Range requests; the whole file
  was fetched and trimmed).
- **Upstream sha256 (full 2,214,030-byte file):**
  `a80c4ebcc673419099c8d366a6923ccbb264cb09cac7ea81b758872764cb6072`
- **Upstream Last-Modified:** Wed, 31 Aug 2022 15:10:20 GMT.
- **Delivery grains:** the record lists one TEI `3009.xml` and four
  renderings of the same text (`3009.epub`, `3009.html`, `3009.mobi`,
  `3009.txt`). Only the TEI file is taken; within it the document grain is
  the poem `<div>` (349).

### `held-ota-2019/3009.xml` — the copy from the old host

- **URL (no longer answers):**
  https://ota.bodleian.ox.ac.uk/repository/xmlui/bitstream/handle/20.500.12024/3009/3009.xml
- **Retrieved:** 2026-07-10; full file 2,214,065 bytes, sha256
  `4cf370226d9329e846eceb78fdaa987735113a02ef998980d6070664775ceed5`,
  Last-Modified Fri, 19 Jul 2019 12:07:26 GMT.

The two full files were compared on 2026-12-13. They differ in two
teiHeader lines only: the LLDS file drops `<email>ota@oucs.ox.ac.uk</email>`
from the publisher block and its `<idno type="ota">` reads
`https://hdl.handle.net/20.500.14106/3009` instead of
`http://ota.ox.ac.uk/id/3009`. Every poem div is byte-identical. The two
trims therefore differ in exactly those two lines, and the adapter test
asserts they mint the same URNs, titles and passages.

## License (verbatim, from the file's own teiHeader availability element)

> `<licence target="http://creativecommons.org/licenses/by-sa/3.0/">
> Distributed by the University of Oxford under a Creative Commons
> Attribution-ShareAlike 3.0 Unported License</licence>`

→ `license_class: attribution`. The LLDS record page agrees ("This item is
Publicly Available and licensed under: Attribution-ShareAlike 3.0 Unported
(CC BY-SA 3.0)"), as did the old OTA record page.

## Trim (owner-approved plan, backlog P12-2, approved 2026-07-10)

Each `3009.xml` here is the upstream file's **teiHeader verbatim** +
`<text><body>` holding **8 of the 349 poem divs, verbatim in upstream file
order** (Beowulf trimmed), + the closing tags. Upstream structure: flat
`<div rend="linenumber" xml:id="…">` per poem — the `xml:id` values are the
canonical Cameron/DOE record numbers — each `<head>` + optional `<bibl>` +
flat `<l>` verse lines (NO `l/@n`; the per-div `<l>` ordinal equals the
printed ASPR line number — Beowulf's div carries exactly 3,182 `<l>`).

| div (Cameron) | Poem | Lines kept | Why |
|---|---|---|---|
| `A3.34.15` | Riddles 75 (Exeter Book) | 2 (whole) | `<foreign xml:lang="rune">` runes |
| `A3.34.22` | Riddles 82 (Exeter Book) | 5 (whole) | `<gap/>` lacunae (incl. a div-level gap BETWEEN lines) |
| `A4.1` | **Beowulf** | **1–24 of 3182** (head+bibl+first 24 `<l>`, ordinals genuine) | the demo passage (`Hwæt! We Gardena…`) + `<caesura/>` + `<unclear>` |
| `A16` | A Proverb from Winfrid's Time | 2 (whole) | `<g ref="ecaudata">ę</g>` glyphs mid-word (no surrounding space) |
| `A32.1` | Cædmon's Hymn, Northumbrian | 9 (whole) | dialect witnesses are separate texts… |
| `A32.2` | Cædmon's Hymn, West-Saxon | 9 (whole) | …with distinct Cameron ids |
| `A43.5` | For Loss of Cattle (charm) | 16 (whole) | title collision pair — identical `<head>`… |
| `A43.10` | For Loss of Cattle (charm) | 13 (whole) | …distinct `xml:id` (why title-slugs were rejected) |

Extraction was mechanical (regex over div blocks keyed by `xml:id`, blocks
copied byte-verbatim; the Beowulf block cut after the 24th `</l>` with the
`</div>` re-closed at upstream indentation). The LLDS trim's header is a
verbatim prefix of the LLDS file and each of its div blocks occurs verbatim
in it (checked 2026-12-13). 80 `<l>`, well-formed, NFC (upstream is already
NFC throughout); 11,980 bytes (LLDS) / 12,015 bytes (old host).

Corpus-wide facts verified on the full sample and relied on by the parser:
`<caesura/>` is always space-padded (never flush against text), `<l>` never
carries attributes, `<head>` is always plain text, divs never nest, and the
file is NFC.
