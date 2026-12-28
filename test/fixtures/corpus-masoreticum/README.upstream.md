# Masorah notes from Corpus Masoreticum with German working translations

**English** · [Deutsch](README.de.md)

The Masorah notes (Masora parva, Masora magna, Masora finalis) of **1,550 published manuscript pages from 18 Hebrew Bible manuscripts**, as transcribed by the project [Corpus Masoreticum](https://corpusmasoreticum.de/) (Heidelberg Center for Jewish Studies) and published in its edition platform [BIMA](https://bima2.corpusmasoreticum.de/manuscripts) – here as an offline text dataset, with

- a **German working translation** of every one of the 26,969 transcribed notes (92,315 readings), each reading marked `draft` or `partial`;
- **word references** from the notes to the Masoretic text (Westminster Leningrad Codex), checked word for word;
- a flat **table** (`data/notes.tsv`) with one row per reading for use in a spreadsheet.

The data were prepared for the free desktop library [Safran](https://github.com/mitkin89/Safran), where they form the Masora tool. This is **not an official publication of Corpus Masoreticum**, and not a critical edition: the Hebrew text is the published BIMA transcription (snapshot of 24 November 2026); facsimile images are not included.

## Contents

| File | Content |
| --- | --- |
| `data/manuscripts/<manuscript>.json` | per manuscript: the pages with their BIMA link, Bible references of the main text, and all contexts (`BibleText`, `mp`, `mm`, `mf`, glosses …) with their readings, as published. SVG geometry, images and editor metadata are omitted. |
| `data/translations-de/<manuscript>.json` | German working translations, keyed by context UUID; each reading is bound to its source reading UUID |
| `data/translations-de/index.json` | totals, review rounds and status of the translations |
| `data/notes.tsv` | one row per Masorah reading: manuscript, page, link, chapters on the page, context, type, label, Hebrew text, references, German, status, uncertain parts, method |
| `data/word-links.json` | word references from notes to verses and word positions of the MT, and checked comparison references (`citations`) |
| `data/index.json` | catalogue: manuscripts, pages, chapter index, counts, source and hashes of the BIMA snapshot |
| `reports/` | import report (hashes of every source response), word-link audit, per-reference citation audit |
| `scripts/` | the scripts that produced the data (they run inside the Safran repository) and `validate.cjs` |
| `manifest.json` | Safran commit, input hashes, file hashes and totals of this export |

The 18 manuscripts: B32inf. (Ambrosiana), Berlin Ms. or. fol. 1213, Berlin Ms. or. quart. 9, BnF hébreu 5 and 6, British Library Add. 15282 (Duke of Sussex), Add. 21160 (Yonah Pentateuch) and Or. 2091, Parma 3289, Copenhagen Cod. Heb. 11 (Ebermannstadt Pentateuch), Munich Cod. hebr. 2, Okhla Halle 4, Bodleian Canonici Or. 137, Valmadonna 1, Vat. Urb. ebr. 1, Vat. ebr. 14 and 468, Vienna Cod. Hebr. 16. Only pages marked as published in the Corpus Masoreticum project are included; these are single pages, not complete manuscripts.

## The German translations

They are **working translations**, made to help reading, not verified scholarly renderings. Recurring Masorah formulas are rendered consistently; quotations from Bible verses follow older German Bible translations also included in Safran (mostly Philippson, also Zunz, Hirsch, Mendelssohn, Herxheimer and others), named per reading in `edition`. Uncertain or untranslated parts stay visible in brackets and are listed in `uncertain`; such readings have the status `partial`. Abbreviations are not silently expanded and the Hebrew text is never changed. Prepared with AI assistance for Safran (2026), in two review rounds; current totals are in `data/translations-de/index.json`.

## Word references

A note is linked to a word of the MT only when its label matches exactly within the Bible text of the same manuscript page (pointing and word dividers ignored, divine-name abbreviations `יי` matched to `יהוה`; no fuzzy matching). Several matches remain several targets. A word link is a reading aid, not a verified scholarly anchor. Details: `reports/word-links-audit.json` and `reports/citation-audit.json`.

## Check

```sh
node scripts/validate.cjs
```

checks the file hashes against `manifest.json`, that every German reading belongs to an existing source reading of the same note, and the totals.

## License

- Hebrew transcriptions and all data derived from them (including the German translations and word references): **[CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/)**, as published by Corpus Masoreticum. See [LICENSE.md](LICENSE.md).
- `scripts/`: MIT (from Safran).

Please credit both: *Corpus Masoreticum, Heidelberg Center for Jewish Studies (BIMA transcriptions)* and this dataset with its version.

## Citation

See [CITATION.cff](CITATION.cff).
