# stepbible-lexicons fixtures

Retrieved 2026-12-20 from STEPBible-Data (github.com/STEPBible/STEPBible-Data),
directory `Lexicons`, at commit `5de0a47f35f0fc13dfe1430d104e5db8a4285f9c`
(the commit stepbible-tagnt and stepbible-tahot pin). Raw URL shape:

    https://raw.githubusercontent.com/STEPBible/STEPBible-Data/5de0a47f35f0fc13dfe1430d104e5db8a4285f9c/Lexicons/<file>

Cut from HTTP range reads (the header, windows of rows, the file ends); no
whole file was downloaded.

License: CC BY 4.0 — every file header ("Data created by www.STEPBible.org
based on work at Tyndale House Cambridge (CC BY 4.0)") and the repo README.
TBESH's header adds, of its Meaning column: "These are based on the Abridged
BDB by Online Bible, © Larry Pierce of OnlineBible.net … They are for
guidance only. Permission should be gained from Online Bible before these
are applied in any project." — so the adapter leaves that column out; the
rows here keep it byte-identical as upstream prints it (a test excerpt, not
an application of the definitions).

## Delivery grains upstream serves (directory listing at the commit)

| Grain | File | Taken? |
|---|---|---|
| TBESH — brief Hebrew lexicon | `TBESH - Translators Brief lexicon of Extended Strongs for Hebrew - STEPBible.org CC BY.txt` (3,288,115 bytes) | **accepted**: dictionary `tbesh`, one entry per row |
| TBESG — brief Greek lexicon | `TBESG - Translators Brief lexicon of Extended Strongs for Greek - STEPBible.org CC BY.txt` (4,736,983 bytes) | **accepted**: dictionary `tbesg`, one entry per row |
| TFLSJ — formatted full LSJ | `TFLSJ  0-5624 …` (23,831,907) and `TFLSJ extra …` (8,377,140) | not taken: the full LSJ is held (lexica); never fetched |
| older TBESH | `Older Formats/TBESH …` (1,377,074) | not taken: superseded; never fetched |

#fetch writes only the two accepted files (each in its own directory), so
no rejected grain can appear in this source's tree; a stray `.txt` counts as
unrecognized.

Inside a file the grains are: the documentation header (with a sample name
table in TBESG's — rows opening "Herod@…", "- Named", "$=====", never an
entry), the column-header row, and the entry rows opening with an H/G number
— the accepted grain.

## Files (byte-identical excerpts, upstream line order kept)

- `TBESH/…` — the header (lines 1-54), the first 10 entries (H0001G–H0008:
  three disambiguations of H0001, Aramaic H0002/H0004/H0007, the name
  H0005), H0430G–I (אֱלֹהִים, "a Name of H3068G"), H0776G–H (אֶרֶץ, the
  root of a TAHOT fixture token), and the file's last two entries
  (H9048–H9049, suffix tags with no language letter) through the end of
  file.
- `TBESG/…` — the header (lines 1-90), the first 12 entries (G0001G–G0010,
  "the Greek of" pointers into the Hebrew numbers), G0025–G0026 (ἀγαπάω,
  ἀγάπη), and the file's last two entries (G21501–G21502) through the end of
  file.

## Reconciliation

Upstream advertises no entry total; the first dry parse records the counts.

Git blob ids at the commit (the adapter's pins): TBESH
`df4dabb25973ed2df6fbdae0345b8cb446711e2f`, TBESG
`d61029c1f7aaaa629d272aa4bc2ba14678ede0de`.
