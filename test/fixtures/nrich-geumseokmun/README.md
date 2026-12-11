# nrich-geumseokmun fixtures — 한국금석문 (NRICH)

Retrieved 2026-12-11 from the research portal of the National Research
Institute of Cultural Heritage (국립문화유산연구원), portal.nrich.go.kr.
Licence: KOGL Type 1 (공공누리 제1유형, attribution) — the Open API page
for the database (apiView.do idx=51) and the Data Set page (dataView.do
ex_idx=51) both say so, and every sample record's own KOGL code is 371
(Type 1). Credit: 국립문화유산연구원, 한국금석문.

`canonical/` mirrors what `fetch` writes under `canonical/nrich-geumseokmun/`.

## Delivery grains upstream serves

| Grain | URL | Taken? |
|---|---|---|
| Open API record (metadata only, no text) | `http://portal.nrich.go.kr/kor/openapi.do?idx=51&firstindex=<first row>&recordcountperpage=<last row>` | kept as the census (`catalog/`) |
| Record page (metadata + every reading and translation) | `https://portal.nrich.go.kr/kor/ksmUsrView.do?menuIdx=584&ksm_idx=<id>` | **the document** (`inscriptions/<id>.html.gz`) |
| Per-text viewer popup | `https://portal.nrich.go.kr/kor/ksmPandokView.do?ksm_idx=<id>[&pan_idx1=…]` | rejected — specimen `inscriptions/3-pandok.html`, skipped by rule |
| Bulk 판독/해석문 export | `https://portal.nrich.go.kr/kor/ksmPandokExcelDownload.do?menuIdx=584` | rejected — not pinned (below) |
| List export, images, rubbings, PDF reports, bibliography | various | not texts; never fetched |

The API answers over **http** only (https returns an empty XML prolog).
`recordcountperpage` is the LAST row number, not a page size; a range of
7,000 rows answered 502, ranges of 1,000 answered.

The bulk export was downloaded once for the format study (19 MB zip, two
OLE2/BIFF8 `.xls` workbooks, 15,336 text rows): the inscription-name and
reading/translation columns are empty in every row (blank cells), so no
text can be tied to its inscription. It is not pinned here — a binary
workbook cannot be trimmed to a small sample without re-writing it.

## Files

- `canonical/catalog/rows-00001-00500.xml` — the API's response prolog and the
  `<data>` records for ksm_idx 3 (ROW_NUM 1) and 1149 (ROW_NUM 373),
  verbatim, cut out of the 1–1000 range response.
- `canonical/catalog/rows-00501-01000.xml` — the record for ksm_idx 2512 (ROW_NUM
  762), the same way.
- `canonical/inscriptions/3.html.gz` — 이계신도비 (1629): two readings, two
  translations.
- `canonical/inscriptions/1149.html.gz` — 서울 이윤탁 한글영비 (1536): Literary
  Chinese readings with the Hangul warning lines.
- `canonical/inscriptions/2512.html.gz` — 광개토왕릉비 (414): three of its fifteen
  readings (pan_idx 8495, 8494, 8485 — the first footnoted, with glyph
  images) and one translation (8496).
- `canonical/inscriptions/3-pandok.html` — the viewer popup for ksm_idx 3, verbatim.

## Trimming recipe

Each record page was parsed with Nokogiri and re-serialized keeping only
`div.detail_tech` (title + metadata list), `div.markArea` and
`div.detail_view` with its overview box and its readings/translations box
(the bibliography, related-material and navigation sections dropped; for
2512 the other readings' `<tr>` rows removed), wrapped in a minimal
`<html>` shell, then gzipped with mtime 0 — exactly how `fetch` stores a
page. Text inside the kept sections is untouched.
