# okinawa-go-jiten fixtures

Retrieved 2026-12-23 from https://mmsrv.ninjal.ac.jp/okinawago/ (NINJAL,
the Okinawa-go Jiten 沖縄語辞典 data edition; doi:10.15084/00002266).
Licence, verbatim from the page: "沖縄語辞典 データ集は クリエイティブ・コモンズ
表示 4.0 国際 ライセンスの下に提供されています。" (CC BY 4.0). Files
Last-Modified 2017-05-26.

## Delivery grains (everything upstream serves)

The page serves three workbooks and nothing else (no API, no other
format):

| file | sheet | rows | adapter |
|---|---|---|---|
| `okinawa_01.xlsx` (1,417,613 bytes, sha256 38fe3e32…) | 沖縄語辞典データ化 — the main text, Okinawan → Japanese | 14,550 (header + 14,549 entries) | TAKEN — the `okinawa-go-jiten` shelf (ryu) |
| `okinawa_02.xlsx` (564,226 bytes, sha256 3dfb7c6e…) | 615-816 索引 — the Japanese → Okinawan finder index | 10,233 (header + 10,232) | SKIPPED BY RULE — reverse index, Japanese headwords |
| `okinawa_03.xlsx` (23,904 bytes, sha256 d9dfe060…) | 843-847 行政区域別一覧 · 847-849 琉球列島主要島名一覧 — the place-name appendix | 58 + the islands sheet | SKIPPED BY RULE — gazetteer appendix |

Each lands in its own subdirectory (`okinawa_0N/okinawa_0N.xlsx`), the
layout `fetch` writes.

## The trims

- `okinawa_01/okinawa_01.xlsx` — every member verbatim EXCEPT
  `xl/worksheets/sheet1.xml`, cut to the header and sheet rows 2, 3, 4
  (the three `?aa` homographs), 5, 9 (a `]` accent-fall headword), 31
  (`?aata、najuN`: two accent types and a digitizer's note carrying a
  furigana run), 38 (register 文), 68 (a `C` substitute), 154
  (`?agi=juN`: five senses, conjugation-class part of speech), 457
  (supplement column), 1105 (`buta-,-buta`: no accent type), 6343
  (the ㊀/㊂ note), 6394 (`keesi`: a furigana run inside sense 2), 14549
  and 14550 (the last page); and `xl/sharedStrings.xml`, rebuilt to only
  the strings those rows reference (each `<si>` verbatim, `<v>` indices
  remapped). Rows keep their original `r` numbers.
- `okinawa_02/okinawa_02.xlsx` — the same cut: header and sheet rows 2,
  3, 7 (the rejected grain's specimen).
- `okinawa_03/okinawa_03.xlsx` — the whole file, verbatim.

The trim script rewrites just those two parts of each zip archive; the
substitute characters the page's table declares (`?` for ʔ, `C S Z` for
Ҫ Ş ʐ, `]` for ¬, `О҇` for the nasalized vowel) are upstream's and stay.
