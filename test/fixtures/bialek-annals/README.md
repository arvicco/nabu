# bialek-annals fixture

Retrieved 2026-12-24 from Zenodo record 10182428 (v1.0, published
2023-11-21): "Linguistic annotation of the Old Tibetan Annals", Joanna
Bialek — "a deep linguistic annotation of the Old Tibetan Annals-I (PT
1288 + ITJ 750)".

- URL: https://zenodo.org/api/records/10182428/files/Bialek%20Annotation%20PT%201288%20ITJ%20750_19-11-2023.xlsx/content
- Upstream file: 1,183,563 bytes, md5 4b54fcbf85e9a0e3a4378e2cc9b9a86b
  (the record's own checksum), sha256
  8de846020cdb39eecf414e72cf4b4316336b1bdf35e1c0dfc0f226ca1aac506a.
- Licence: the record's licence field `cc-by-4.0`, "Creative Commons
  Attribution 4.0 International".

## Delivery grains

The record serves one file, an xlsx workbook of 14 sheets:

| Grain | Taken? |
|---|---|
| sheet "PT 1288+ITJ 750": one row per morpheme token, 44 columns; 7,833 token rows + the header + 2 empty styled rows at the end (the record's "7,836 rows"); lines `l.1`–`l.307` (one written `(l.60)`) | **the document** (one text), passage = manuscript line |
| sheet "metadata": the text's header (title, date, shelf-marks, edition, annotators, project) | read into the document's metadata |
| sheet "ann_tiers": the definition of every column | skipped by rule, counted (specimen kept) |
| sheets CL-ETYM, CLITIC, POS, POS_SPEC, NOUN, VERB, PHRASE, COMP, SEM, CLAUSE, COPULA: tag inventories | skipped by rule, counted (POS kept as the specimen) |

The record's siblings (10182422 interlinear annotation and translation,
10182413 diplomatic transliteration, 17387581 IOL Tib J 370/6) are PDF
only and are not fetched.

## The trim

The text sheet is cut to the rows of fifteen lines, chosen for what they
exercise: 1 (first line, a restored letter, a sentence translation),
2, 3 (an illegible line), 10 (an illegible slot before a vowel), 12
(contractions, the reversed gi gu, a triple shad), 23 (`g.yug`, Wylie's
prefix dot), 52–54 (the join of PT 1288 and IOL Tib J 750: Bialek marks
the second manuscript from line 54, OTDO from 53), 60 (labelled
`(l.60)`), 122 (`ɣwaṅ`, a Chinese name), 138 (`bcan.to.`, a tsheg inside a
cell), 289 (`qan`, the a-chen; `mywa`), 306 (`mȷad`), 307 (the last
line, and the two empty rows after it). Row numbers are upstream's; the
merged-cell ranges wholly inside the kept rows are kept; metadata,
ann_tiers and POS are whole; the other ten sheets, their printer settings
and the three footnote names pointing at dropped rows are removed; the
shared-strings table is rebuilt with the 844 strings the kept cells use.
No cell value is changed.
