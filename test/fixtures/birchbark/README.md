# birchbark fixtures

Retrieved 2026-12-11 from the birchbark-restoration repository
(github.com/Maximkou1/birchbark-restoration), pinned commit
`678b1e927544f1d12807c6ee41e0d12cb21038ef` (main, 2026-09-09):

    https://raw.githubusercontent.com/Maximkou1/birchbark-restoration/678b1e927544f1d12807c6ee41e0d12cb21038ef/data/birchbark_classes.jsonl

The whole file is 1,214,698 bytes, 1,259 lines (one JSON record per line),
sha256 `99a4528fff996c8b144f1405357e0811f0a50e698ac9e85719a1067b85a6afb6`.
`birchbark_classes.jsonl` here is a TRIM: 13 of its lines, byte-verbatim and
in file order (the file is sorted by the number as a string) — upstream
lines 34, 101, 279, 374, 413, 586, 849, 1032, 1051, 1162, 1172, 1181, 1235:

| number | why |
|---|---|
| 1029/980 | a letter the editors joined from two finds |
| 109 | a private letter (Zhiznomir to Mikula) |
| 199 | Onfim's alphabet: four genre labels joined by " // " |
| 292 | the Karelian charm (language krl) |
| 327 | a pseudo-inscription with no legible text — the rejected-grain specimen |
| 488 | the Latin Venite exultemus (language lat) |
| 732 | genre "-": the category label stands in for the genre |
| 9 | Gostiata to Vasil' — the letter cross-checked against gramoty.ru |
| 915-И | the icon painter's labels (genre иконопись) |
| Свинц. 1 | a lead letter (Novgorod) |
| Смол. 2/3 | a joined Smolensk letter |
| Ст. Р. 13 | a Staraya Russa debt list |
| Ст. Ряз. 1 | Staraya Ryazan, genre "-" |

Licence: the repository is licensed Apache License 2.0; its README names
gramoty.ru as the source of the birchbark records. gramoty.ru's footer reads
"© 2023 – Национальный исследовательский университет «Высшая школа
экономики»; Институт славяноведения Российской академии наук" and states no
terms. The letters are medieval texts (11th–15th c.).

## Upstream's delivery grains

The repository serves the birchbark material in these forms:

| grain | adapter |
|---|---|
| `data/birchbark_classes.jsonl` — one record per letter: `original` (the edited text), `number`, `date`, `date_interval`, `region`, `category`, `genre`, plus the derived `target`, `masked`, `date_target`, `category_mapped` | TAKEN — one document per record, one passage (`original`); the derived fields are never stored |
| a record whose `original` holds no letter once the `[GAP]` marks are removed (pseudo-inscriptions, a pen trial, an unclear fragment) | REJECTED by rule, counted in discovery_skips — specimen: 327 |
| `data/splits/test_b.jsonl`, `data/splits/*/test_b.jsonl`, `data/splits/test_b_tokens_*.jsonl` | never fetched — the gatherer's masked-restoration test sets (birchbark and epigraphy lines with spans cut out, and model-tokenized copies); `train/eval/test_a.txt` are empty placeholders |
| `data/date_bins.py`, the `baseline/`, `pretrained/`, `from_scratch/` code | never fetched — experiment code |

gramoty.ru itself serves one HTML page per letter (photographs, drawings,
the text in lines, Russian and English translations, the excavation and
manor, bibliography) and no export; this adapter does not crawl it.

## Reconciliation

Upstream's README describes the classification dataset without a total;
the file holds 1,259 records with 1,259 distinct numbers. Dry parse of the
whole file through the adapter, 2026-12-11: 1,254 documents / 1,254
passages, 0 errors; 5 skipped by rule (327, 399, 680, Смол. 11, Ст. Р. 27 —
only "[GAP]"), 0 unrecognized; 1,254 + 5 = 1,259.

## The text layer, checked against gramoty.ru

gramoty.ru's page for letter 9 (read 2026-12-11) prints the text in lines,
with the line-break hyphen "‐" (U+2010) where a word runs over ("даѧ‐ / лъ");
its page for 753 marks a lost start with "-" ("-ÍLGEFAL"). The file writes
both as "[GAP]" ("даѧ[GAP]лъ", "[GAP]ÍLGEFAL") and joins the lines with
spaces. The editorial brackets ("[е]же") are the site's.
