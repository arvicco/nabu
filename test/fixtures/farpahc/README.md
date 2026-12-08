# FarPaHC fixtures — the Faroese Parsed Historical Corpus, version 0.1

Retrieved 2026-12-08 from the CLARIN-IS record
http://hdl.handle.net/20.500.12537/92 (Faroese Parsed Historical Corpus
(FarPaHC) 0.1), bitstream
https://repository.clarin.is/repository/xmlui/bitstream/handle/20.500.12537/92/farpahc-v0.1.zip?sequence=5&isAllowed=y
(`farpahc-v0.1.zip`, 519,318 bytes, sha256
`573b471dc5d809a6844a73a2369b131ce90df143e13722ae20486e61a209fcf8`, MD5
`5dc722bdf60c20b997df9035846ffabb` as the record states). Licence, the
record verbatim: "This item is Publicly Available and licensed under:
Creative Commons - Attribution 4.0 International (CC BY 4.0)". The release
`README` (copied here whole) offers the contents dual-licensed, GNU LGPL 3
or later or CC BY 4.0 or later.

## Upstream's delivery grains

The zip holds TWO top-level entries — the release directory
`farpahc-v0.1/` and the archiver's `__MACOSX/` — so the unpacked zip root
is the tree, and this fixture keeps that layout:

| grain | what it is | the adapter |
|---|---|---|
| `farpahc-v0.1/psd/*.psd` (3) | the parsed text: Penn bracketing behind a `/* … */` header comment, form-only word leaves, fused `.-.` punctuation, case-suffixed tags, `(CODE VS:…)` verse markers | **taken — one document per file, one passage per tree** |
| `farpahc-v0.1/info/*.info` (3) | the per-text record (Author, Birthdate, TextId, Textname, Edition, Reprinted, Spelling, Text online, Translation, Date, Genre, Wordcount, Sample) | mined onto its psd's document |
| `farpahc-v0.1/tagged/*.tagged` (3) | the same leaves as form / tag columns | **rejected** — a derived view; skipped by rule |
| `farpahc-v0.1/txt/*.txt` (3) | one sentence per line with its ID | **rejected** — a derived view; skipped by rule |
| `farpahc-v0.1/README~` | an editor backup, byte-identical to `README` | **rejected** — skipped by rule |
| `farpahc-v0.1/.DS_Store`, `__MACOSX/**` (19 AppleDouble members) | macOS archiver litter | **rejected** — skipped by rule |
| `farpahc-v0.1/README`, `cc-by-4.0.txt`, `gpl.txt`, `lgpl.txt` | release notes and licence texts | read for the manifest; not grains |

Reconciliation against upstream (dry parse of the whole zip): 3 psd → 3
documents, 3 info records all paired, 27 skipped by rule, 0 unrecognized
— the record's three texts.

## The trimmed texts

Each psd fixture keeps the file's header comment byte-for-byte, then the
listed top-level tree blocks byte-for-byte (block ordinals 0-based in the
upstream file, each with the whitespace that follows it), in file order.

| fixture | blocks kept | why |
|---|---|---|
| `psd/1823.ntmatt.rel-bib.psd` | 0–4, 55–58, 110, 567 | the book and chapter headings (`<heading>` … `</heading>`), the unmarked 1:1, verses 1:2 and 1:25 continued across trees, the chapter-two opening with `$` split words, `<dash/>` entity markup (block 110), and `(LB blíva)` — LB as the verb "become" (block 567) |
| `psd/1928.ntacts.rel-bib.psd` | 0–2, 17 | three verses inside one tree, `(" ")` quote leaves, a `*XXX*` code leaf, `(CODE <paren>)` (block 17) |
| `psd/1936.ntjohn.rel-bib.psd` | 0–3, 27 | John 1:1 across three trees, then 1:2; a quoted speech (block 27) |

The info files are whole, except that one trailing space after
`Wordcount:	17758` in `1928.ntacts.rel-bib.info` could not be kept
(the reader strips it either way; its unit test covers the shape).

## The rejected-grain specimens

- `farpahc-v0.1/tagged/1823.ntmatt.rel-bib.tagged` — the first two
  sentence blocks of the upstream file, unchanged.
- `farpahc-v0.1/txt/1823.ntmatt.rel-bib.txt` — the first two lines of the
  upstream file, unchanged.
- `farpahc-v0.1/README~` — whole.

The `.DS_Store` and `__MACOSX` AppleDouble members are binary Finder
metadata (and `.DS_Store` is ignored by this repository), so they are not
pinned here; the adapter test places files under those exact names in a
temporary copy and asserts the skip by rule.

## Re-cutting

Download the zip above, check its sha256, unzip, and copy the header plus
the listed blocks of each psd (top-level balanced parenthesis groups, each
with the whitespace that follows it), the three info files whole, the
README and its backup whole, and the two specimens as described.
