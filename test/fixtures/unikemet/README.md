# unikemet fixture

Trimmed REAL excerpt of Unicode 18.0's Unikemet.txt (the normative
Egyptian Hieroglyph data file of the UCD — the Egyptian analogue of
Unihan). Retrieved 2026-12-20 from
https://www.unicode.org/Public/18.0.0/ucd/Unikemet.txt (header
`Unikemet-18.0.0.txt`, `Date: 2026-05-19`; 1,474,905 bytes, 5,067
codepoints; sha256
a6c03de18f40f54df5bf3ea6c3152f23075ba8647520e98ea80e8e0352d65a33).
First cut 2026-08-09 from the 17.0 file (1,482,071 bytes, sha256
a7b46c19e24355257030b73be046c71b172595ec4a106867d3f988e3a4007208); the
18.0 re-cut changed four lines: header lines 1–3 and U+13EC7's
kEH_UniK (`HJ N046` → `N046`).

Cut: the complete header comment block (lines 1–32, license pointer and
field documentation verbatim) + every line of fourteen complete sign
blocks, byte-verbatim in upstream order:

- U+13000 — A1 seated man: core, Classifier, full concordance row
  (kEH_JSesh/kEH_HG "A1", kEH_IFAO "1,1")
- U+13057 — B7 at 17.0; 18.0 gives it no JSesh code (B7 names no
  codepoint at 18.0 — the card's code-history note)
- U+1305D — legacy (kEH_Core L), kEH_AltSeq carrier, NO description —
  the sparse-field honesty case
- U+130C8 — kEH_JSesh `D66 D245`: a multi-valued (space-delimited)
  JSesh field — every token is a code of the sign
- U+13108 — F10 at 17.0; no JSesh code at 18.0 (F10 moved)
- U+13143 — G5 falcon: Logogram (Horus), kEH_FVal ḥr — the aes
  hiero_inventar join exemplar
- U+1316D — G39 pintail duck: kEH_FVal `sꜣ ` with a trailing space
  (upstream pads 230 values at 18.0; the seam strips them)
- U+13171 — G43 quail chick: Phonemogram, kEH_FVal w
- U+131AF — kEH_JSesh `M1E M48`, the other multi-valued JSesh field
- U+1320E — N29: kEH_Desc with a LEADING space (` A sandy hill slope.`)
- U+13216 — N35 water ripple: Phonemogram n — attested in the aes
  fixture's hiero_inventar (incl. beside N35A, the bounded-match trap)
- U+13460 — Extended-A block, kEH_Core absent (default N), UniK A001F
- U+13B83 — F10 at 18.0 (it pointed at U+13108 before)
- U+13EC7 — N46 (Extended-A): the tla-hf `<g>N46</g>` escape lane; its
  kEH_UniK lost the "HJ " prefix at 18.0

Field census at 18.0 (whole file): kEH_Cat/kEH_UniK 5,067 · kEH_Core
4,499 · kEH_Desc 4,395 · kEH_Func 4,384 · kEH_FVal 4,218 · kEH_JSesh
3,860 · kEH_HG 3,752 · kEH_IFAO 2,726 · kEH_AltSeq 98 · kEH_NoRotate 44
· kEH_NoMirror 4. Every (codepoint, field) pair is unique; kEH_JSesh
code tokens are globally unique.

## Refresh

Re-fetch the versioned URL above (a NEW Unicode release is a NEW pin —
owner call) and re-grep the same codepoints.
