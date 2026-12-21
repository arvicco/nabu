# Beta maṣāḥǝft Manuscripts fixtures — Ethiopic manuscript catalogue TEI

Real upstream files, byte-for-byte (no trims), retrieved **2026-12-20**:

- records from `github.com/BetaMasaheft/Manuscripts` (branch `master`,
  commit `804b89dca5bedabb05fbec5e1ac1e5fe7811ebde`, 2026-12-18);
- `authority/places/` from `github.com/BetaMasaheft/Places` (commit
  `c93aebc82e92391237053cd26337229bc9bb16c6`, 2026-12-19);
- `authority/institutions/` from `github.com/BetaMasaheft/Institutions`
  (commit `b6a63bb03f50321f1d34ce85eee911634e47caa6`, 2026-12-11), by
  `raw.githubusercontent.com/BetaMasaheft/Institutions/master/<path>`.

The tree mirrors the canonical layout the adapter fetches: the Manuscripts
repository at the root (one directory per holding collection), the two
authority repositories under `authority/`.

## Delivery grains (census of the whole repository, 20,757 XML files)

| grain | count | adapter |
|---|---|---|
| manuscript/inscription record, in-file `<licence target=".../by-sa/4.0/">` | 20,553 | **document** |
| record whose metadata licence is CC BY-NC 4.0 (John Rylands, Manchester) | 10 | skipped by rule (pinned: `Manchester/JRyl15.xml`) |
| non-record file: repo packaging (`repo.xml`, `build.xml`, `expath-pkg.xml`), `facsimile*.xml`, `transkribus*.xml` HTR exports, `<id>text.xml` / `edition.xml` transcription sidecars, one `msDesc.xml` fragment | 194 | skipped by rule (pinned: `repo.xml`) |
| record under any other licence | 0 | unrecognized (loud) |

Upstream's own count: the repository holds 20,757 XML files (the desk
re-census of 2026-12-10 read 20,754): 20,553 + 10 + 194 = 20,757.

Of the 20,553 documents, 2,682 carried passages in the dry parse of
2026-12-20 (23,380: incipit 13,244 · explicit 3,708 · colophon 650 ·
addition 3,104 · transcription units 2,674; gez 22,374 · amh 1,006) and
17,871 were catalogue-only (`text_layer: none`); 116 units skipped by
rule. Once the lect registry held Tigrinya (`tir`) and Tigre (`tig`), the
dry parse of 2026-12-21 over the same tree took their 97 units (ti 33 →
tir, tig 64): 2,685 documents carry 23,477 passages, 17,868 are
catalogue-only, and 19 units skip by rule, named per document — tags the
parser then read as no language claim (ar 8, get 4, grc 3, and one each of
cop, he, sv and the capitalized "Gez"). Read record by record the same
day, 17 of them are taken ("Gez" and "get" as gez; ar, grc and he as the
Arabic, Greek and Hebrew they tag, written in Ethiopic script); cop and
sv still skip.

## The records

- `LondonBritishLibrary/orient/BLorient666.xml` — a Sǝnkǝsār codex: two
  additions quoting Gǝʿǝz (`e1` the scribe's name, `a1` an OwnershipNote
  whose `<q>` holds a `<placeName>`), one addition described only in
  English (`e2`, yields nothing); origDate 1667–1682 evidence "reign";
  repository INS00001BL (the British Library) and no origPlace — unplaced.
- `LondonBritishLibrary/orient/BLorient557.xml` — the Horologion: a
  colophon with its own xml:id, two additions; origPlace
  `ref="INS0330DDQ"` (Dabra Ḍaḥay Qʷǝsqʷām, Gondar — the institution
  record carries a point), origDate 1737–1738; provenance prose naming
  persons/places by empty ref elements.
- `Abennat/MSL008.xml` — an ʾAbǝnnat school book: a colophon with the
  cataloguer's folio note in Latin script (mixed_script), repository
  INS0972MahdaraSebhat, origDate evidence "internal-date".
- `RomeALincei/ANLcr50.xml` — a glossary: an Amharic incipit (`am` → amh)
  and a Tigre explicit (`tig` → tig; relabelled copies in the test pin
  `ti` → tir and the skip of a tag without a registry node).
- `DabraSahl/ADSfragm16.xml` — a fragment with a transcription in the body
  (`div type="edition"`), read through the works citation scheme.
- `RIE/newinscriptions/RIE68.xml` — a catalogue-only inscription record:
  origPlace LOC4639Matara (with its own point, cert low), the period
  keyword PreAks, repository "unknown".
- `RIE/RIE276.xml` — the Monumentum Adulitanum (Greek): three alternative
  origDates in ISO astronomical years (-0246 … -0221), catalogue-only for
  this adapter (Greek is not taken); its origPlace LOC1261Adulis is not in
  the fixture authorities — a dangling ref stays unplaced.

## Authorities

`authority/places/4001-5000/LOC4639Matara.xml`,
`authority/places/3001-4000/LOC3577Gondar.xml`,
`authority/institutions/INS0001-INS0100/INS00001BL.xml`,
`authority/institutions/INS0301-INS0400/INS0330DDQ.xml`,
`authority/institutions/new/INS0972MahdaraSebhat.xml`.

Licence: every file above carries `<licence
target="http://creativecommons.org/licenses/by-sa/4.0/">` except the
pinned rejects (`JRyl15.xml`: CC BY-NC 4.0 in-file; `repo.xml`: none).
