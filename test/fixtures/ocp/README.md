# Online Critical Pseudepigrapha fixtures

Real upstream files from
https://github.com/OnlineCriticalPseudepigrapha/Online-Critical-Pseudepigrapha
(branch master, commit bb8b0565f7f8cfe64455b6f68149c9f2c9da4ba7, retrieved
2026-12-20), under `static/docs/` at their upstream paths.

Licence: the repository README — "Text editions and TEI XML files in
static/docs/ — Creative Commons Attribution 4.0 International (CC BY 4.0) …
with attribution to the Online Critical Pseudepigrapha and the individual
editor named in each document's header metadata."

## Delivery grains upstream serves (static/docs/)

| grain | path | taken? |
| --- | --- | --- |
| book (one work) in the grammateus XML: versions → units → readings tagged with witnesses | `<Work>.xml` (66 files) | parsed; the **document is one version in one ancient language** (a version titled with several languages — "Polyglot (Hebrew, Greek, Latin)", "Greek and English" — one document per language) |
| translation versions (the project's English and French) | inside each book | not documents: the `translation` / `translation_fr` layers of the version they pair with |
| witness (manuscript) | `<ms>` / `<manuscript>` + `reading@mss` | not documents: the base reading (option 0) is the text, every other reading a `variants` object |
| versions without units (TJob's Coptic) | inside a book | skipped by rule |
| twin files repeating a combined book's version | `2Bar-Syr.xml`, `Esdr.xml`, `Jubi.xml`, `TAbA.xml`, `TAbB.xml` | skipped by rule while the combined file is present |
| TEI diplomatic transcription of one manuscript | `DeathJos.xml` (the Ge'ez Death of Joseph, EMML 1939; its header: an unreviewed draft, the only edition of the Ge'ez text) | parsed (re-read 2026-12-21): one document, one passage per manuscript column, the translation column of the same id as its `translation` |
| TEI-rooted file with no diplomatic transcription | `ApDan_TEI.xml` (lemmatized twin of ApDan, CC BY-NC header) | not a document (counted in the skips): its words, with lemma, part of speech and morphology tag, ride ApDan.xml's Greek passages as the `tokens` layer; that document takes class nc |
| TEI export of every book | `tei/<Work>.xml` (67) | skipped by rule |
| drafts and backups | `drafts/`, `backups/` | skipped by rule |
| introductions and rights statements | `intros.json` | read for the rights note and the dates' raw wording |
| DTD, ctags files | `grammateus.dtd`, `tags` | not content |

Upstream's own count: the reader index (`static/js/reader.js`
OCP_DOCUMENTS) lists 67 documents — the 66 grammateus files and
DeathJos.xml; ApDan_TEI.xml is the 68th top-level XML file.

## Files

Trimmed with a script that keeps, in every version, the units of the first
N refs and drops emptied divs (everything kept is verbatim):

- `1En.xml` — 1 Enoch: Ethiopic (5 refs, Bertalotto's variants), Latin
  Fragments and Greek, with their English and French versions. The Qumran
  Aramaic version and its translations are removed (upstream reserves its
  bracketed reconstructions).
- `PssSol.xml` — Psalms of Solomon, first 3 refs: an untitled version with
  the 13-witness apparatus (omissions included).
- `4Q548.xml` — first 3 refs: Qumran Aramaic, eight editors as witnesses.
- `AdamEve.xml` — first 2 refs: Greek and two Latin editions (Meyer, Mozley).
- `TAbr.xml` — first 2 refs of both recensions; `TAbA.xml` — its twin,
  first 2 refs (the twin specimen).
- `drafts/4Q548.xml`, `backups/TAdam.xml.bak` — first ref (rejected-grain
  specimens).
- `DeathJos.xml` — cut by whole lines from the file at the same commit,
  re-cut 2026-12-21: the header, the diplomatic columns of fol. 162r
  (a, b) and of fol. 168r (a, the smaller-script lower block of a, b),
  the normalized columns of fol. 162r, the normalization table and the
  translation columns of fol. 162r; the layout div (the transcriber's
  page notes) is left out. `ApDan_TEI.xml` — header and the first two
  verses (2.1, 2.2: the tagged twin whose tokens ride ApDan.xml's Greek).
- `ApDan.xml` — the Apocalypse of Daniel, first 3 refs (2.1–2.3), added
  2026-12-21 from the same commit: the edition the twin tags; 2.3 is a
  verse the trimmed twin does not carry.
- `intros.json` — the entries of the fixture works only.

Whole: `Ps151.xml` (the polyglot), `Theoph.xml` (Greek and English in one
version), `CithDavid.xml` (the second dialect: `<manuscript>`, `@lang`,
`option="base"`), `grammateus.dtd`, `tei/Theoph.xml`.
