# engishiki fixtures

Retrieved 2026-12-24 from Zenodo, release r02 of the National Museum of
Japanese History's Engishiki datasets:

- 24578235 — 延喜式校訂テキストデータセット (TEI/XML), the critical text,
  2026-11-27: 20 files, `engishiki_v<book>_r02_public.xml`, books 5, 8–11,
  14, 17, 21–25, 27, 29, 32, 36, 37, 39, 41, 42 (48.6 MB).
- 24618702 — 延喜式現代語訳データセット, the modern-Japanese translation,
  2026-11-28: 8 files, `engishiki_v<book>_ja_r02_public.xml`, books 9, 10,
  11, 17, 22, 24, 32, 39.
- 24618735 — 延喜式英訳データセット, the English translation, 2026-11-28:
  2 files, `engishiki_v<book>_en_r02_public.xml`, books 37 and 39.

Each file was checked against the md5 its record publishes before
trimming. The fixture tree `tree/` mirrors the adapter's workdir: one
subdir per file (`v39`, `v39_ja`, `v39_en`, …).

Licence: the Zenodo licence field reads `cc-by-4.0` on all three
records; each file's own `publicationStmt/availability` reads
"本データは国立歴史民俗博物館の利用規定に基づき公開されています。" and
`<licence target="https://creativecommons.org/licenses/by/4.0/">この作品は
クリエイティブ・コモンズ 表示 4.0 国際 ライセンス（CC BY 4.0）の下に提供されて
います。</licence>`.

## Delivery grains

Each record serves only its TEI files, one per book — 30 in all, every
one TAKEN (a book of the text is a document; a translated book its -ja or
-en sibling). Inside a file: the header (respStmt list, the witness list,
the editorial declarations, the commodity taxonomy and unit declarations
— 32,000 lines), the standOff registers (places, offices, relations), the
body (the units: 首題, 式題, 条, 尾題, 本奥書, 奥書) and the IIIF facsimile
list. The body is read; the rest is a declared residue. The web viewer
(khirin-t.rekihaku.ac.jp/engishiki/) serves the same data.

## The trims

Each file keeps its header through `</publicationStmt>` (title statement
with every respStmt, and the licence), then `</fileDesc></teiHeader>`; the
standOff and the facsimile are cut; the body keeps every non-article
unit and only the article divs listed, whole and verbatim:

- `tree/v39/engishiki_v39_r02_public.xml` — articles 391001, 391002,
  391005 (three apparatus entries), 392001 (`<lb/>` and indented
  `<seg>`), 392002; the empty 本奥書.
- `tree/v39_ja/…` and `tree/v39_en/…` — the same five articles in the two
  translations (ruby; summaries; the translator's notes).
- `tree/v24/engishiki_v24_r02_public.xml` — articles 241018 (the
  commodity `<measure>` markup with a 〈…〉 note inside a measure) and
  241076; the 本奥書 layout table.
- `tree/v8/engishiki_v8_r02_public.xml` — article 081001; the 本奥書
  table and the 奥書 with a copyist's colophon in the apparatus.
- `tree/v37/engishiki_v37_r02_public.xml` — article 371010; the one
  text file whose book div carries no `@n` (only `xml:id="volume37"`;
  the -en sibling carries `n="37"`), cut on 2026-12-24 after the first
  sync quarantined it.

The trims were cut line-wise from the pretty-printed files, so every kept
element is byte-identical to upstream.
