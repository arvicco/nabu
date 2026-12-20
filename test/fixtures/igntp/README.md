# igntp fixtures

Real IGNTP transcriptions of Greek manuscripts of Ephesians, cut from the
deposit zip of University of Birmingham eData record 1109 ("Transcriptions
of Greek manuscripts of the Epistle to the Ephesians", H. A. G. Houghton,
A. Myshrall, C. J. Smith, 2024-05-16, doi:10.25500/edata.bham.00001109),
retrieved 2026-12-20 — ONE request for
`https://edata.bham.ac.uk/1109/7/Ephesians-transcriptions.zip`
(23,289,211 B, md5 `80c47de724556640c5a61656b47ce1c8` = the record's stated
checksum, sha256 `e631ea6a649579f3bb584d623938bee88f56862a908fa35b0907781cfd41dce9`).
`robots.txt` disallows only `/cgi/`. The tree has the shape the adapter's
fetch leaves in `canonical/igntp/`: the transcriptions under `eph/`.

**License:** the record states "Licence: Creative Commons Attribution 4.0"
(https://creativecommons.org/licenses/by/4.0) on the zip and on each
manuscript file. Six fixtures carry a CC BY 4.0 header statement
("Attribution 4.0 International (CC BY 4.0) Available for re-use under a
creative commons license provided attribution is made to the original
creators." — or, in the INTF-made P92, "This work is licensed under a
Creative Commons Attribution 4.0 Unported License"); `NT_GRC_1837_Eph.xml`
carries the header "Available for noncommercial re-use provided attribution
is made to the original creators and the subsequent derivative is licensed
as ShareAlike (Creative Commons by-nc-sa)" — kept here under that licence
(non-commercial, attributed, same terms), the adapter giving its document
class `nc`. Credit: the
International Greek New Testament Project and the transcribers each
header names.

## Upstream's delivery grains (enumerated at fixture time)

| Grain | Where | Taken? |
|---|---|---|
| The deposit zip: `ecm_ephesians/NT_GRC_<GA>_Eph.xml`, one TEI file per manuscript (163) | record file 7 | **yes — the document grain** (one document per manuscript) |
| The ECM base text, `ecm_ephesians/NT_GRC_basetext_Eph.xml` | inside the zip | **no — skipped by rule**: an edition, not a manuscript; its header reserves the Novum Testamentum Graece text to the German Bible Society. Specimen in `local/fixtures/igntp/` (not redistributable) |
| Manuscript files whose header still reads "Creative Commons by-nc-sa" (GA 1, 33, 665, 0320, 1240, 1837) | inside the zip | **yes** — the record says CC BY; the stricter header statement is carried as the document's licence class `nc`. Specimen: `eph/NT_GRC_1837_Eph.xml` |
| The depositor's `.git/` repository (22 MB), `.DS_Store`, `__MACOSX/` AppleDouble forks | inside the zip | no — never unpacked (not text; a `.git/` under canonical/ would make the tree an embedded repository) |
| The 163 manuscript files one by one | record files 10–172 | no — the same transcriptions; the zip subsumes them |
| The verse-by-verse synopsis (`Ephesians-synopsis.xml` / `.html`) | record files 5, 6 | no — derived from these files |
| The IGNTP XML guidelines | ePapers 4301 | no — documentation |

Reconciliation: the record describes "XML transcriptions of 163 manuscripts"
and lists 163 manuscript files; the zip's 164 `NT_GRC_*_Eph.xml` members are
exactly those + the base text. Accepted 163 (157 attribution + 6 nc) +
skipped by rule 1 = 164.

## Files (`eph/`)

Trimmed with a Nokogiri script: the header kept as is; the listed verse
abs (`ab n`) kept whole and unchanged; every other ab removed; the page
(`pb`) and column (`cb`) each kept verse opens on restored directly before
it; other body elements outside the abs kept only when the next ab is kept;
divs left empty removed. Kept content is byte-faithful but re-serialized
(single-line upstream files become indented).

- `NT_GRC_P92_Eph.xml` — WHOLE (8,794 bytes): P92 (Cairo, P. Narmuthis
  inv. 69.39a+69.229a), Eph 1:11–13, 19–21; an INTF transcription (Unported
  statement, `(C) 2020 INTF`), `supplied source="na28"`, `unclear`, `gap`,
  a corrector's `και` above the line in `app/rdg/seg`.
- `NT_GRC_012_Eph.xml` — TRIMMED to the inscriptio, 1:1–3, 4:26 and the
  subscriptio: 012 Boernerianus (Dresden, A 145b) — `seg type="margin"`
  glosses (ουσια, αγανο), page-top chapter number (`num`) and running title
  (`fw`), a correction, the title and colophon as `Eph.inscriptio` /
  `Eph.subscriptio`, the sourceDesc `listWit` (xml:id), the respStmt credits.
- `NT_GRC_1838_Eph.xml` — TRIMMED to the inscriptio, 1:1, 3:11–12: the
  interleaved page-split parts (`3.11 part="I"`, `3.12 part="I"`, `3.11
  part="F"`, `3.12 part="F"`).
- `NT_GRC_075S_Eph.xml` — TRIMMED to the inscriptio and 1:1–2: the
  supplement a later hand wrote into GA 075 (the `S` file name and title,
  the same Liste key 20075), untranscribed commentary `note`s, margin
  chapter numbers.
- `NT_GRC_2008_Eph.xml` — TRIMMED to 4:15–17: the scribe wrote 4:16 twice
  (two abs `Eph.4.16`, no part attribute) — a dittography.
- `NT_GRC_L156_Eph.xml` — TRIMMED to 1:15–18 as they stand in three
  lections (S3W6D5, S3W6D6, S3W11D7): 1:16–17 read three times, 1:18 twice,
  the lection incipit αδελφοι.

- `NT_GRC_1837_Eph.xml` — TRIMMED to 1:1–2: 1837 (Grottaferrata, A. β. 3),
  the CC BY-NC-SA header.

## Restricted specimen (`local/fixtures/igntp/eph/`, gitignored)

- `NT_GRC_basetext_Eph.xml` — TRIMMED to 1:1–2: the ECM base text.

## Re-cut

Download the zip (one GET, the URL above), check the sha256, unzip
`ecm_ephesians/NT_GRC_*_Eph.xml`, and trim as described, keeping the
verses listed per file.
