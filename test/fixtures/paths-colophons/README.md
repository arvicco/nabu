# paths-colophons fixtures

Retrieved 2026-11-30 from the PAThs project's coptic-texts repository
(github.com/paths-erc/coptic-texts — "Tracking Papyrus and Parchment Paths:
An Archaeological Atlas of Coptic Literature", ERC, Sapienza Università di
Roma), pinned at commit `65f8d1dfab5657ba2b5c4e77ecb81e74c55e24bd` (master,
2024-12-02, "Typo fix"; the repository has no tags or releases). The adapter
fetches GitHub's commit-addressed archive

    https://codeload.github.com/paths-erc/coptic-texts/zip/65f8d1dfab5657ba2b5c4e77ecb81e74c55e24bd

(372,661-byte zip, sha256
`36390c882634dbca1387bec5f29b1fae9e8539acaa7ffd6e958b8177fb854236`,
byte-identical across two downloads at pin time; one top directory
`coptic-texts-<commit>/`, which maps onto the workdir). Raw URL shape for a
single file: `https://raw.githubusercontent.com/paths-erc/coptic-texts/<commit>/<path>`.

Licence: upstream's README.md (not checked in here — this file takes its
place in the fixture root, and the adapter counts both as the same
repository-furniture grain), verbatim: "All the documents are licensed CC
BY-NC-SA 4.0 (https://creativecommons.org/licenses/by-nc-sa/4.0/). See the
individual files and subdirectories for more licensing information."

## Upstream's delivery grains (the whole pinned tree, 270 files)

| grain | count | adapter |
|---|---|---|
| `colophons/paths.colophons.<n>.xml` — one TEI colophon file (n = 1..272, nine numbers unused) | 263 | TAKEN — one document each |
| `cc0152.xml`, `cc0256.xml`, `cc0407.xml`, `cc0418.xml` — the long Lives (Paul of Tamma, Apollo/Phib, Aphou, Longinus and Lucius) | 4 | REJECTED by rule — held in Coptic SCRIPTORIUM (its life-paul-tamma / life-phib / life-aphou / life-longinus-lucius corpora name these very files as their source) |
| `paths-schema.xsd` — the validation schema | 1 | REJECTED by rule (a grammar) |
| `README.md` — the licence statement | 1 | REJECTED by rule (furniture) |
| `.gitignore` | 1 | REJECTED by rule (housekeeping); no specimen here — git would treat a checked-in copy as this directory's own ignore file |

The four "homiletic" texts upstream's README mentions are these Lives; none
is a homily. No colophon is held elsewhere in the catalog (the Scriptorium
corpora carry no colophon grain).

## Files (all WHOLE, byte-identical to upstream at the pin)

- `colophons/paths.colophons.1.xml` — Sahidic donation colophon to the
  monastery of Shenoute; donor, copyist (Μαθέος), places with PAThs ids;
  the era date "Κατὰ χρώνου τῶν ἁγίων μαρτ(ύρων) χ̅ν̅ϛ̅" (AM 656).
- `colophons/paths.colophons.2.xml` — the numeral BEFORE the era
  ("ϩⲛ̄ⲧⲙⲉϩ ⲯⲋ̇ ⲛ̇ⲣⲟⲙⲡⲉ ⲛ̇ⲇⲓⲟⲕⲗ(ⲏⲧⲓⲁⲛⲟⲥ)", AM 706); a placeName without ref.
- `colophons/paths.colophons.16.xml` — the only file with TWO body `<p>`;
  a `<date type="liturgies_ceremonies">`; Greek inside a Coptic paragraph.
- `colophons/paths.colophons.31.xml` (added 2026-12-28, copied from the
  held tree at the same pin) — Greek, dated by the Hijra only ("ἔτους
  Σαρακη[νῶν] τμθ", AH 349).
- `colophons/paths.colophons.80.xml` — MALFORMED (tag mismatch); the
  numeral fused to the ordinal prefix ("ϩⲛ̄ ⲧⲙⲉϩⲱ︦ⲡ︦ⲅ︦", AM 883); a second
  date in the editors' expansion ("ⲙ(ⲁ)ⲣ(ⲧⲩⲣⲱⲛ) ⲱⲡⲑ", AM 889) with the
  Saracens' year beside it (AH 560); the placeholder id `paths.places.000`.
- `colophons/paths.colophons.83.xml` — a wholly Greek colophon (grc).
- `colophons/paths.colophons.85.xml` — MALFORMED (`<persName type="copyist"
  "paths.persons.9">`, an attribute without a name): libxml's recovery loses
  the paragraph after the first line; the adapter re-reads it from the markup.
- `colophons/paths.colophons.104.xml` — eight `<p fol="…">` paragraphs, one
  per folio.
- `colophons/paths.colophons.115.xml` (added 2026-12-28, copied from the
  held tree at the same pin) — Bohairic and Greek; three eras side by side:
  the world year "τοῦ κόσμου ͵ϛ︦φ︦ι︦ζ︦" (6517, the Alexandrian count),
  "σταυρωθίς α︦ι︦ζ︦" and "μάρτυρος ψ︦μ︦α︦" (AM 741).
- `colophons/paths.colophons.148.xml` — MALFORMED (no closing `</TEI>`).
- `colophons/paths.colophons.184.xml` — Bohairic; the thousands numeral
  "͵ⲁ︦ⲟ︦ⲇ︦" (AM 1074).
- `colophons/paths.colophons.230.xml` — the header title names ANOTHER file
  ("paths.colophons 197"); a one-line fragment with no era date.
- `cc0256.xml` — rejected-grain specimen (the Life of Apa Phib, held in
  Coptic SCRIPTORIUM's life-phib corpus).
- `paths-schema.xsd` — rejected-grain specimen (the schema).

## Reconciliation (whole-tree dry parse, 2026-11-30)

263 colophon files → 263 documents / 271 passages (261 files carry one
`<p>`, paths.colophons.16 two, paths.colophons.104 eight), 0 parse errors;
7 skipped by rule (4 lives + schema + README + .gitignore), 0 unrecognized.
43 documents dated by their era year; 126 carry a tagged place; 4 are
wholly Greek; 8 are recovered from malformed XML.
