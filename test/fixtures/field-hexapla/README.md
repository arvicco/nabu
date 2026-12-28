# field-hexapla fixtures

Field's Hexapla — Frederick Field, *Origenis Hexaplorum quae supersunt*
(Oxford 1875) — as transcribed by I. M. Itkin, repository
github.com/mitkin89/field-hexapla at tag **1.1.0** (the release archived as
Zenodo record 24519472, doi:10.5281/zenodo.24519472; the record's zip,
md5 b483c8584efc02c3ffd18b1450e604bd, 15,941,548 bytes, is this tag's tree —
its data/Ruth.json is byte-identical to the tag's). Retrieved 2026-12-28.
Raw URL base: `https://raw.githubusercontent.com/mitkin89/field-hexapla/1.1.0/`.

Licence (LICENSE.md, kept here whole): Field's edition is in the public
domain; the transcriptions, footnote translations, structured data and
assessments CC BY 4.0; `morphology/` CC BY-SA; `scripts/` MIT.

## Delivery grains upstream serves

| Grain | Upstream count | Taken? |
| --- | --- | --- |
| `data/<Book>.json` — per book, verse units keyed by MT chapter:verse | 39 books, 15,840 verses, 26,963 units, 33,456 footnotes | **taken**: one document per book, one passage per verse |
| `transcription/<book>/NNNN.txt` — the printed page as transcribed | 1,838 pages | rejected: the same text the data/ units were split from |
| `footnotes-en/<book>/NNNN.txt` — English footnote pages | 1,712 pages | rejected: carried per unit in data/ (`notes[id].en`) |
| `assessments/*.json` — model-written explanations, classifications | 5 files | rejected: modern commentary, not Field |
| `morphology/*.json` — parsings of the Greek forms | 4 JSON files | rejected: derived tool output (CC BY-SA) |
| `scripts/`, `docs/` | — | tooling and instructions, not text |

## Files

- `data/Ruth.json` — whole (39 verses, 57 units, 66 notes; Origen's signs, a
  sign-list "gap" unit at 1:8).
- `data/Genesis.json` — TRIMMED to 1:1, 1:2, 1:3, 1:11 and the notes they
  cite (upstream's layout: indent 1, ensure_ascii off). 1:2 carries the
  Symmachus reading `ἡ δὲ γῆ ἐγένετο ἀργὸν καὶ ἀδιάκριτον` (Field I, p. 7)
  and a unit continued across the page.
- `data/Psalms.json` — TRIMMED to 1:1 (an auctarium line), 22:1, 23:1, 23:2
  — MT numbering, Field's own (21:1, 22:1 …) in `field`.
- `data/Ecclesiastes.json` — TRIMMED to 1:2 (Ἀ. Θ. one reading, Οἱ λοιποί)
  and 1:14, a verse whose only unit has a lemma and no reading (omitted).
- `data/Isaiah.json` — TRIMMED to 7:14 (Field II, p. 443: the LXX's ἡ
  παρθένος with "Ἀ. Σ. Θ. ἡ νεᾶνις" in parentheses, then Aquila's and
  Symmachus's whole verse).
- Rejected-grain specimens, whole: `transcription/ruth/0591.txt`,
  `footnotes-en/ruth/0591.txt`, `assessments/vorlage-deutung.json`,
  `morphology/open-forms.json` — the adapter counts each skipped by rule.
- `LICENSE.md` — whole.

## Reconciliation (dry parse of the whole tag, 2026-12-28)

39 documents; 15,791 passages = the README's 15,840 verses less 49 verses
whose units carry a lemma but no reading (named per document in
`omitted_verses`); 26,914 units kept = 26,963 less those 49 units.
