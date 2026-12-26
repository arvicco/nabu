# compaul fixtures

Real COMPAUL transcriptions of the Old Latin witnesses of the Pauline
letters, cut from the four deposit zips of University of Birmingham eData
records 209–212 ("Transcriptions of Latin witnesses to Romans / 1
Corinthians / 2 Corinthians / Galatians produced by the COMPAUL Project",
H. A. G. Houghton et al., 2018-08-13, doi:10.25500/edata.bham.00000209 …
00000212), retrieved 2026-12-26 — ONE request per zip:

| Record | Zip | Bytes | md5 (= the record's) | sha256 |
|---|---|---|---|---|
| 209 | `https://edata.bham.ac.uk/209/1/Romans.zip` | 633,935 | `c807c94d7c848e9ba43d08483a863551` | `44b6bfb3069ce3a36459b130b6f7a78f3e55e8eac37f9741f1487e3cc489b07a` |
| 210 | `https://edata.bham.ac.uk/210/1/1Corinthians.zip` | 565,483 | `7686c4c0d1efa9383b6db664488cc104` | `516da0a5dc3839ab732695e177ee32c4ebbc33ecc03b1d1f3f19610942e3ad19` |
| 211 | `https://edata.bham.ac.uk/211/1/2Corinthians.zip` | 405,077 | `31ccac0d716caf195899ff698fbdc10c` | `242871c3a4b9c7977af2192a802ffc89a490492456f3dc20a64e2d83e0be451a` |
| 212 | `https://edata.bham.ac.uk/212/1/Galatians.zip` | 281,139 | `78b60bff3f5ddad9f839a38cdef66915` | `8974c7d6f1a9bc3794bc8788af83ecc4771a6d18df0039c529c54274f19416fc` |

`robots.txt` disallows only `/cgi/`. The tree has the shape the adapter's
fetch leaves in `canonical/compaul/`: each letter's files under `rom/`,
`1cor/`, `2cor/`, `gal/`.

**License:** every record states "Licence: Creative Commons: Attribution
4.0" (https://creativecommons.org/licenses/by/4.0) on the zip and on each
file; every header: "Licensed under a Creative Commons Attribution 4.0
International License (CC BY 4.0): available for re-use provided
attribution is made to the original creators and an indication is given
of any changes made." The trims below are such changes. Credit: the
COMPAUL project and the transcribers each header names.

## Upstream's delivery grains (enumerated at fixture time)

| Grain | Where | Taken? |
|---|---|---|
| `<NN>_<siglum>.xml` at the zip root, one TEI file per witness (NN = the INTF book number: 06 Romans, 07 1 Corinthians, 08 2 Corinthians, 09 Galatians; siglum = `VL<n>` for a manuscript, the Vetus Latina author siglum for a commentary or florilegium: AMst, AU, HI, PEL, MAR, RUF, THr, CAr, spe, spm, tes, for) | each record's zip | **yes — the document grain** (one document per witness and letter) |
| `<NN>_basetext.xml`, the Stuttgart Vulgate (fifth edition) the transcriptions were made on | each zip | **no — skipped by rule**: an edition, not a witness; the Vulgate is held as its own source. Specimen: `gal/09_basetext.xml` (its header licenses it CC BY) |
| `__MACOSX/` AppleDouble forks | each zip | no — never unpacked |
| The same files one by one | each record's files 2…34 | no — the zip subsumes them |

Reconciliation: Romans "23 manuscripts and 9 commentaries or florilegia" =
32 + the base text = the zip's 33; 1 Corinthians 20 + 7 + 1 = 28; 2
Corinthians 20 + 7 + 1 = 28; Galatians 17 + 10 + 1 = 28. Accepted 113 + 4
skipped by rule = 117. One accepted file is malformed upstream:
`07_VL77.xml` (1 Corinthians in VL 77, Codex Boernerianus) opens
`<hi rend="alt">` inside a `w` at line 259 and never closes it — the parser
refuses it (ParseError), so 112 documents load.

## Files

Trimmed with a Nokogiri script: the header kept as is; the listed abs
kept whole and unchanged; every other ab removed; the page (`pb`) and
column (`cb`) each kept verse opens on restored directly before it; divs
left empty removed.

- `gal/09_VL84.xml` — WHOLE: VL 84 (Vatican, Reg. lat. 9, foll. 2–3), a
  list of Pauline lections: six Galatians lections out of book order, each
  opening on a rubricated lection title (`fw type="lectTitle"`).
- `gal/09_VL75.xml` — TRIMMED to 1:1: VL 75, Codex Claromontanus (Paris,
  BnF grec 107), the Latin side of a Greek-Latin bilingual — its
  `altIdentifier type="Gregory-Aland"` names GA 06.
- `gal/09_AMst.xml` — TRIMMED to the incipit and 1:1–2: Ambrosiaster's
  commentary, transcribed from Vogels' edition — the incipit as
  `div type="incipit" n="B09incipit"` around an ab with no n, the edition's
  reading beside its apparatus (`rdg type="editorial"` / `"variant"`).
- `gal/09_basetext.xml` — TRIMMED to 1:1–2: the rejected base text.
- `rom/06_VL271.xml` — WHOLE: VL 271 (Toledo, Biblioteca del Cabildo 35-6),
  Rom 8:22–27.
- `1cor/07_VL73.xml` — WHOLE: VL 73 (London, BL Add. MS 30846), 1 Cor
  12:1–13.
- `2cor/08_VL31.xml` — WHOLE: VL 31 (Milan, Ambrosiana T. 27 sup.), 2 Cor
  1:19–22 and a letterless 10:5.

## Re-cut

Download the zip (one GET, the URL above), check the sha256, unzip the
`<NN>_*.xml` members, and trim as described.
