# madras-lexicon fixtures

Retrieved 2026-12-30 from
github.com/ThaniThamizhAkarathiKalanjiyam/TamilLexiconDictionary, default
branch at commit `00ad68c4a2f9cea3011ade8c471925d29fc04b0c` (2022-02-13,
"hiall"), by a shallow clone. The files sit one level down in
`TamilLexiconDictionary/`, keeping the clone's layout (the copier's own
`README.md` is at its root), and are byte-verbatim — each entry file ends
in a lone CR, as upstream writes it.

## What the copy is

The Tamil Lexicon of the University of Madras (1924–1936), as the Digital
South Asia Library (University of Chicago) serves it at
dsal.uchicago.edu/dictionaries/tamil-lex, copied into one markdown file
per headword by a third person ("Unofficial realease", "Copyleft by
Pitchaimuthu M").

**This copy keeps one entry per spelling.** The file name is the
headword, so where the printed Lexicon has homographs the copy holds only
one of them: `ஆறு` holds "Front, entrance, as of a house" (not 'river',
not 'six'), `படி` "A measure of 34 palam", `அடி` "A herb", `இடி` "Ram,
he-goat" (not 'thunder'). The tree has no other directory; 14 of the
107,450 file names keep a homograph digit (`தீவகம்1`, `தீவகம்2`). The
copy's own cross-references cite homograph numbers of 2 or more for 1,454
spellings it holds as one file — at least 6,326 printed entries absent.
`docs/ஆறு` is kept here as the specimen of that loss.

## Licence

The Digital South Asia Library's Tamil Lexicon page (read 2026-12-30):
"This work is licensed under a Creative Commons License.", linking
creativecommons.org/licenses/by-nc-nd/2.0/ → class `nc`, held unaltered.
The copy's README: "Copyleft by Pitchaimuthu M". The fixtures are
verbatim copies with attribution, as the licence allows.

## Delivery grains (census of the commit above)

| grain | upstream | taken? |
|---|---|---|
| `docs/<headword>` — one entry file per headword, no extension (107,450 files, 38.7 MB) | `docs/` | **taken**: one entry each, entry id = the file name |
| `README.md` — the copier's four lines | root | rejected by rule; specimen kept |

Nothing else is in the tree. No entry count is advertised by the copy or
by the Digital South Asia Library's page; every one of the 107,450 files
opens with the Lexicon's title, the headword and the separator, so all
mint (dry parse 2026-12-30: 107,450 entries, 1 skipped by rule).

## Files

- `docs/கோண்` — a noun with an unlabelled Sanskrit etymon (`<</>ghōṇa.`).
- `docs/தாங்கு-தல்` — a class-5 transitive verb: cognates in brackets on
  its first sense, 23 senses, then the intransitive half numbered 1–7.
- `docs/இடி-தல்` — a class-4 verb with joined cognate labels on the
  grammar line (`[T.K.M. idi.]`).
- `docs/ரஜஸ்` — a "See" cross-reference and a "." placeholder line.
- `docs/குடிமகன்` — "id. +" etymology; a "See" closing the English line,
  its target on the Tamil line under it; the Loc. label.
- `docs/மஞ்சிகம்` — "See தாளி5." (a homograph number in the target); the
  copy's U+009D for ñ in the transliteration.
- `docs/காதலோன்` — a Tamil etymon (`<</>காதல்1.`).
- `docs/கலால்` — an Urdu loan (`U. kalāl`) and the Colloq. label.
- `docs/தீவகம்1` — one of the 14 file names with a homograph digit.
- `docs/ஆறு` — the homograph-loss specimen above.
- `README.md` — the copier's README, the rejected grain.

## `fold-pair/` — the search-fold collision (retrieved with the tree above)

Two more entry files of the same commit, byte-verbatim, kept apart from
the specimen tree so its counts stay as they are: `fold-pair/docs/நீதி`
("Equity, justice") and `fold-pair/docs/நதி` ("Bowing, salutation").
The library-wide search fold once stripped the long ī sign U+0BC0, so the
two shared one headword key; test/store/fold_version_test.rb pins that a
library built before the change still answers as it did and a rebuilt
one keeps the two apart.
