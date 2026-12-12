# Digital Matenagirk Hayots fixtures (Classical Armenian, OCR + machine tagging)

Retrieved 2026-12-13.

- Upstream: Zenodo record 14841249, "Texts of the Digital Matenagirk Hayots
  project (5th century)", v1.0.0, published 2025-02-09, creators GREgORI and
  Calfa — <https://zenodo.org/records/14841249>; one file,
  `MatenagirkHayots.zip` (12,232,075 bytes, md5
  `0deccf69fab83ccb80fb3fdef8ae74d4`, sha256
  `104465e24ed59853c9bed579538a38d31e9f20b8a78ca21fe33e305061207c2a`), GET
  `https://zenodo.org/api/records/14841249/files/MatenagirkHayots.zip/content`.
- License: the record's license field is `cc-by-4.0` ("Creative Commons
  Attribution 4.0 International").
- The record describes itself: "The project involves the process of 2.319
  pages and 542.410 wordforms from 5th cent. AD texts written in Classical
  Armenian by 13 authors (Matenagirk Hayots, volumes 1 and 2) … Text
  transcriptions (OCR; accuracy 99,81%) and linguistic analysis
  (lemmatization and POS-tagging; accuracy under evaluation) are performed
  with AI models developed within the scope of the project, with minimal
  manual proofreading of the results."

## The delivery grains upstream serves

| Grain | What it is | Taken? |
|---|---|---|
| the archive | `MatenagirkHayots.zip` → one top directory `mh_zenodo_20250208/` (39 files) | fetched, unpacked, the top directory stripped (not a document) |
| the author vertical | `MH_1_<vol>_<nn>_<Name>_HYE_text.vert` (13) — one `<doc id="MH 5th Cent. Arm. Auth. - <author>">`, one `<w id>` block per token, five TAB columns: form, folded form, segmented analysis, lemma, POS | **the document** |
| the edition page | `ed. page E` in every `<w id>` (beside `PDF page P` in ten files) | **the passage** |
| the section label | `N (ed. page …)` (Giwt, Anania: paragraph numbers, `Tit.` for titles); `text T, chap. C, par. P (ed. page …)` (Mambre) | rides the passage (`sections`; the page text's lines) |
| the token | one `<w>` block | rides the passage (`tokens`: form, lemma, analysis, pos, section) |
| the plain text | `MH_…_HYE_text.txt` (13) — the same pages by edition line, `$0=MH $1=<name> $8=… $9=…` locator lines, no analysis | **rejected**, skipped by rule; specimen `MH_1_1_03_Koriun_HYE_text.txt` |
| the raw OCR | `MH_…_HYE_ocr.txt` (8) / `MH_…_HYE_ocr..txt` (5, upstream's spelling) — the OCR line by line with locator lines, hyphenation kept | **rejected**, skipped by rule; specimens `MH_1_1_03_Koriun_HYE_ocr.txt`, `MH_1_1_01_Gregor_Lus_HYE_ocr..txt` |

Upstream also points to the printed editions (PDF) on the Matenadaran's
site; they are page images, not taken.

## The files here (all byte-verbatim trims: CRLF and stray TABs kept)

- `MH_1_1_03_Koriun_HYE_text.vert` — the `<doc>` line, every token block of
  edition pages 229–230 (the title page of the Life of Mashtots and the
  next), `</doc>`. 420 tokens.
- `MH_1_1_01_Gregor_Lus_HYE_text.vert` — edition page 148: its `<w id>`
  lines end in a TAB, and it carries the one-column apparatus row `(var.`.
- `MH_1_1_08_Mambre_HYE_text.vert` — edition pages 1095 (the collection's
  title, `Tit.` sections) and 1111 (upstream's misnumbered `par. 27`
  between 96 and 98).
- `MH_1_1_03_Koriun_HYE_text.txt` — the first 30 lines; `MH_1_1_03_Koriun_HYE_ocr.txt`
  — the first 30 lines; `MH_1_1_01_Gregor_Lus_HYE_ocr..txt` — the first 20
  lines (rejected-grain specimens).
