# jenner-khmer fixtures

Retrieved 2026-12-24 from ANU Open Research (the DSpace API, no login):

| volume | record | PDF (ORIGINAL bundle) | bytes | sha256 |
|---|---|---|---|---|
| Philip N. Jenner, *A Dictionary of Pre-Angkorian Khmer* (Pacific Linguistics 597, 2009; doi:10.15144/PL-597) | item 5debee93-ffcd-4196-8949-5c1020c5b5e1 | `597 Jenner.pdf`, bitstream 61e1ea15-abb9-420d-b52f-b0f9bf807925 | 4,785,773 | 2c0940e082ccc0c14e718cf9fac73ce3b8d47f451aaf76d8f69ef01698c6d3bc |
| Philip N. Jenner, *A Dictionary of Angkorian Khmer* (Pacific Linguistics 598, 2009; doi:10.15144/PL-598; hdl 1885/146750) | item 0163e0f3-1099-4a20-a495-3d02ecf782bf | `598 Jenner.pdf`, bitstream 7969050b-1ebc-4f1e-8125-9942742eb332 | 6,180,670 | aac5258eb7d9aabfb5177e1b0f9e0af95b99e00798cbe2633bd3e33948778567 |

Licence, the records' rights fields verbatim: dc.rights "Author/s retain
copyright", "CC BY-SA 4.0"; dc.rights.license "Released under Creative
Commons License (Attribution 4.0 International)"; dc.rights.uri
http://creativecommons.org/licenses/by/4.0 — BY and BY-SA both stated,
taken as BY-SA, the narrower. The books' own imprint page: "Copyright in
this edition is vested with Pacific Linguistics".

## Delivery grains (everything upstream serves)

Each record serves three bundles: ORIGINAL (the PDF — TAKEN), TEXT (DSpace's
own `.txt` extraction of the PDF, e.g. `597 Jenner.pdf.txt`, 1,709,231
bytes — REJECTED: the same text layer flattened, without the bold type
that marks a headword) and THUMBNAIL (an image — REJECTED). Inside each PDF:
front matter (597: PDF pp. 1–28; 598: pp. 1–23 — title, preface, plan,
abbreviations, bibliography, the alphabetical order — REJECTED, skipped by
rule) and the dictionary body to the last page (597: pp. 29–648 = folios
1–620; 598: pp. 24–801 = folios 1–778 — TAKEN; the record is the entry).

The text layer is real (Word → Acrobat Distiller 7, Charis SIL fonts with
ToUnicode maps): the transliteration's diacritics (ṅ ñ ṃ ḥ ā ṛ ʼ) and the
IPA of the pronunciations come through whole.

## The trims

`mutool merge` (mutool 1.28.0) of real pages; the stext extraction of each
trim is recorded beside it (`mutool draw -F stext`, gzipped).

- `pl597/597 Jenner.pdf` — PDF pages 4, 29, 30, 31 (sha256 of the trim
  17e380aac970d71fbbfbf56288f999156b2c49fae4ae764e55b20eb4243fdda4). Page 4
  is the imprint page, the REJECTED front-matter grain's specimen
  ("Copyright in this edition is vested with Pacific Linguistics"). Pages
  29–31 = folios 1–3: the body title and the letter heading k, the
  homonyms ka¹/ka², variants with raised homonym numbers, footnotes,
  cross-reference entries (kak.  See kok.), the dagger, attestations with
  variant prefixes (kamval:K.138:6), quotations, and the outer thumb index
  of letters (folio 3) whose glyphs share the text's baselines.
- `pl598/598 Jenner.pdf` — PDF pages 24, 25, 312, 801 (sha256 of the trim
  ccb9a09307ee6a0f2f5ba664e2e190c67f5824fa09f997f79404aed4471f0896): folios
  1–2 (the first entries, a bold pronunciation slash), folio 289 (opens
  mid-entry; sense numbers raised on quoted forms, ni¹ — superscripts with
  no footnote), folio 778, the last page (the letter heading au, the last
  entry audāryya, a "passim" attestation).
- `pl597.stext.xml.gz`, `pl598.stext.xml.gz` — the recorded extractions.
