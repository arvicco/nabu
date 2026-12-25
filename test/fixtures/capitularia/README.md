# capitularia fixtures

Retrieved 2026-12-25 from https://github.com/cceh/capitularia (branch
`master`, last push 2026-12-14), each file a copy of
`https://raw.githubusercontent.com/cceh/capitularia/master/<path>`, kept
under `repo/` (the adapter's workdir). Every file is whole and
byte-identical except `mss/bk-textzeuge.xml`, which is trimmed (below).

## Upstream's delivery grains (the tree at master, censused 2026-12-25)

713 XML files, 692 with a TEI root. The adapter's sparse clone takes
`mss/*.xml` and `capit/*/*.xml` (689 files, about 27 MB).

- `mss/bk-textzeuge.xml` — THE EDITION: Boretius and Krause's text (MGH
  Capitularia regum Francorum, 1883–1897) as the project's collation base;
  one `<milestone unit="capitulare" n="BK.<n>"/>` per capitulary followed by
  its `<ab>` chapters and rubrics. **ACCEPTED**: one document per capitulary
  (262 live; 52 more are commented out upstream and are not text).
- `mss/<manuscript id>.xml` — THE WITNESSES (343): the manuscript's
  description after Mordek and the transcription of the folios carrying
  capitularies. **ACCEPTED** when the body carries a transcribed block (152):
  one document per manuscript. **REJECTED** (skipped by rule) when the file
  is the description only (191): specimen `mss/montserrat-bdm-995.xml`.
- `capit/{pre814,ldf,post840,undated}/*.xml` — THE REGISTER (342): the
  project's page on each capitulary (German commentary, names, dating by
  each authority, witnesses). **REJECTED** as documents (skipped by rule);
  read as the edited capitulary's date and title. Specimens: the six pages
  of the capitularies in the trimmed edition.
- `capit/lists/*.xml` — the register's machine lists (3). **REJECTED**
  (skipped by rule): specimen `capit/lists/mysql_list.xml`.
- Not in the sparse clone: `mss/lists/` (manuscript lists), `mss/texts/`
  (one trial of the new critical text of BK 137 with a backup copy and a
  German translation, and its Classical Text Editor export), `bibl/`, the
  schemas and the website's code.

No file in the repository is marked reserved, embargoed or not public: the
texts "only available to staff" are not in the public repository, so there
is no specimen of that grain.

## Upstream's own count

344 `mss/*.xml` (the edition + 343 witnesses) and 345 `capit/*/*.xml`.
The full tree through the adapter (2026-12-25): 262 + 152 = 414 documents,
6,041 + 12,604 = 18,645 passages; 191 + 342 + 3 = 536 files skipped by
rule; 0 unrecognized.

## Licence

Every file's `<availability>`: "Die Inhalte sind frei zugänglich und
nicht-kommerziell. Einige Digitalisate und Texte sind aus rechtlichen
Gründen jedoch Mitarbeitern vorbehalten." / "Content is freely available on
a non-commercial basis. Some digital images and texts are only available to
staff due to copyright issues." → `nc`.

## Files

| path | why |
|---|---|
| `repo/mss/bk-textzeuge.xml` | TRIMMED, byte-verbatim line ranges: lines 1–102 (header, body start, BK 1), 1233–1306 (BK 13), 8435–8476 (BK 68), 9041–9201 (BK 77), 12961–12984 (BK 127), 16085–16108 (BK 156), 17714–17784 (the commented-out BK 171), 43135–43137 (closing tags) |
| `repo/mss/bamberg-sb-can-12.xml` | a witness of the 10th c. with rubrics, abbreviations, substitutions and editorial notes; carries BK 77 and BK 156 |
| `repo/mss/paris-bn-lat-1458.xml` | a manuscript in parts (msPart, 9th–12th c.); carries BK 1 |
| `repo/mss/paris-bn-lat-3851.xml` | a small witness of BK 156 |
| `repo/mss/vatikan-bav-reg-lat-1041.xml` | a witness whose description states no date or origin; BK 185b, not in the trimmed edition |
| `repo/mss/montserrat-bdm-995.xml` | REJECTED specimen: the description only |
| `repo/capit/pre814/bk-nr-001.xml`, `bk-nr-013.xml`, `bk-nr-068.xml`, `bk-nr-077.xml`, `bk-nr-127.xml`, `repo/capit/ldf/bk-nr-156.xml` | the register pages of the trimmed edition's capitularies (their dates and titles) |
| `repo/capit/lists/mysql_list.xml` | REJECTED specimen: a register list |
