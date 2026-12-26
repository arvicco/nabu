# dongguk-jeongun fixtures

Trimmed real upstream sample for `Nabu::Adapters::DonggukJeongun`.
Retrieved **2026-12-26** from
`https://raw.githubusercontent.com/kabbala/rimedict/e71c333eba88a415f1acb5d9f951a889f1d9a7d1/%E6%9D%B1%E5%9C%8B%E6%AD%A3%E9%9F%BB-1448.csv`
(the repository's last commit, 2018-07-21). Full artifact: 129,473 B,
2,205 data rows, sha256
`8947a65d08d2a2954ebba615d5a92778482d9e19ed7ba34043c627d4a54213bb`.

## Licence and provenance (verbatim)

The repository has no LICENSE file (GitHub's licence field: null, read
2026-12-26). Its README, for this file: "based on http://ko.wikisource.org".
Korean Wikisource's licence (api.php rightsinfo, read 2026-12-26):
"Creative Commons Attribution-Share Alike 4.0". The book is of 1448 →
class `attribution`.

## Delivery grains

The repository serves three files: `README.md` (the column key — read,
not fetched), `東國正韻-1448.csv` (TAKEN: one row per homophone group)
and `洪武正韻-四庫全書-1781.csv` (the Hongwu zhengyun, a Chinese rhyme
book — another work, not fetched by this source). Inside the taken
file the adapter's grain is the character slot of a group's cell; the
one rejected slot shape — a hangul reading written into the character
cell — is pinned below (row 756).

## Rows kept (header + 12 rows, byte-verbatim; data-row numbers of the full file)

| row | group | why |
|---|---|---|
| 1 | 1-1-1 揯 그ᇰ | the first row; 𢫮 outside the BMP; 絚 (also in 1-3-1) |
| 2 | 1-3-1 亙 그ᇰ〮 | the one-dot departing tone; 絚 again under another reading |
| 3 | 1-4-1 亟 극〮 | two bracketed characters outside Unicode ([棘棘], [礻亟]) |
| 9 | 1-3-4 業 ᅌᅳᇰ〮 | the old initial ᅌ (U+114C) and final ᇰ (U+11F0) |
| 26 | 1-1-12 彌 므ᇰ | "[ 亻瞢]" — a stray space inside a bracket |
| 38 | 1-1-17 挹 ᅙᅳᇰ | the old initial ᅙ (U+1159); "[雁+骨]" |
| 143 | 3-4-1 國 귁〮 | the entering tone |
| 157 | 4-1-5 斗 도ᇰ | 東 — the define probe |
| 170 | 4-2-8 那 노ᇰ〯 | the ONE decomposed reading upstream (U+1102 U+1169 U+11F0 U+302F) — NFC composes 노 and keeps ᇰ and the two-dot rising tone; the cell is a single unencoded character [多農] |
| 756 | 10-1-7 那 난 | REJECTED SLOT: "難난〯" — a hangul reading in the character cell; no entry, it rides as cell_note |
| 909, 910 | 11-4-16 呑 | the one repeated group key (튜ᇙ〮 / 뜌ᇙ〮); the second becomes 11-4-16b |

52 entries: 53 slots less the one stray.

## Census at fixture time (full artifact)

2,205 groups; tone 1/2/3/4 = 685/543/606/371 rows; 26 rhyme groups, 91
rhymes, 23 initials. Cells: 16,527 code points (16,443 without the
bracket marks); 16,387 slots; 16,386 entries after the one stray;
11,239 distinct headwords; 42 bracketed characters outside Unicode.
One row is not NFC upstream (row 170 above).
