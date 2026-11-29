# Kyprianos fixtures — the Würzburg ritual-texts database, export of 24 July 2026

Retrieved 2026-11-29 from the help page's §6 "Downloadable Data"
(https://www.coptic-magic.phil.uni-wuerzburg.de/index.php/kyprianos-help-page/):

| file | bytes | sha256 |
|---|---:|---|
| `wp-content/uploads/2026/07/Kyprianos_Manuscripts_24.07.2026.csv` | 2,307,576 | `5c494654afc3c2900ff37e7bf85570960a0a8a64d02811297c69851b2c8c5996` |
| `wp-content/uploads/2026/07/Kyprianos_Texts_exports_24.07.2026.csv` | 2,390,251 | `727b7ecefdc90e6d63df73163ffada571992e6c98234b0053e3ddc8a1cafc1c2` |
| `wp-content/uploads/2026/07/Kyprianos_Texts_24.07.2026.csv` (rejected) | 2,369,500 | `15705996dc68430f756a3666e28050e6896f1a4263164968ffc7ffd772d51df9` |

Licence (the help page, §8 Usage Policy): "The Kyprianos Database is made
available under the Open Database License:
http://opendatacommons.org/licenses/odbl/1.0/. Any rights in individual
contents of the database are licensed under the Database Contents License:
http://opendatacommons.org/licenses/dbcl/1.0/" — attribution, share-alike
on adapted databases. These trimmed extracts are offered under the same
licence, credited to the Kyprianos Database (Julius-Maximilians-Universität
Würzburg).

## Upstream's delivery grains

Every file is comma-separated, every field quoted, each record ending in a
bare CR (no LF anywhere; a CR inside a quoted field is the field's own line
break).

| grain | what it is | the adapter |
|---|---|---|
| Manuscripts table, 24.07.2026 | 1,172 records, one per object (KYP M&lt;n&gt;): sigla, category, contents, languages, dialect, dates, findspot and writing place with Trismegistos place ids, TM numbers, material, form | **taken** — read for every document's manuscript metadata; the 1,058 manuscripts no text cites become metadata-only documents |
| Texts exports table, 24.07.2026 | 355 records, one per text (KYP T&lt;n&gt;): the edition, the English translation, dialect, copy dates, editors, bibliography, apparatus | **taken — one document per text, one passage per numbered line, the translation as the `-en` sibling** |
| Texts table, 24.07.2026 ("Text table (updated 24/7/2026)") | 354 records — the exports table less KYP T361, every shared record field-equal | **rejected** — a subset; never fetched; skipped by rule |
| Manuscripts 31.3.2025; Manuscripts and Texts 2.2.2024 and 21.12.2022 | the older versions | **rejected** — superseded; never fetched (the same skip rule covers any dated `Kyprianos_*.csv` in the tree) |

The help page links the exports table under the "Older versions" row
labelled 31/3/2025, but the file is dated, and was uploaded, on 24 July 2026
(its Last-Modified is later that day than the Texts table's).

Reconciliation against upstream (dry parse of the two pins): 1,172
manuscripts = 114 cited by texts + 1,058 catalogue documents; 355 texts →
355 documents (353 with passages, 2 editorial-only) / 6,806 passages; 353
`-en` siblings / 6,622 English passages; 0 errors, 0 unrecognized.

## The trimmed files

`release/` is the workdir the tests run against, laid out as the fetch
lands it (`manuscripts/`, `texts/`, one pinned file each). Each file keeps
the header record and whole records only, byte-verbatim (cut from the
download by record — a CR outside quotes — into this directory; nothing
re-serialized).

`texts/Kyprianos_Texts_exports_24.07.2026.csv`, 7 of 355 records:

| text | why |
|---|---|
| KYP T32 | Sahidic with Fayumic features; links its Coptic Scriptorium edition |
| KYP T45 | a page heading before line 1; translation markers equal the lines |
| KYP T55 | upstream repeats line label 22 (the block rule); same manuscript as T45 |
| KYP T254 | "[no linguistic content]" — editorial-only, metadata-only |
| KYP T344 | front and back of an ostracon, lines restarting at 1 (`b2:`); a doubled translation marker; Scriptorium link |
| KYP T1505 | Greek, "9 [51]" line-plus-running-count numbering, two manuscript categories |
| KYP T6970 | one unnumbered line (the whole-text "all" passage) |

`manuscripts/Kyprianos_Manuscripts_24.07.2026.csv`, 10 of 1,172 records:
the six manuscripts those texts cite (KYP M44, M84, M135, M176, M641,
M3985) and four that no text cites — M491 (two TM numbers), M2106
(undated), M2254 (Greek, a BCE date, a findspot with no TM id), M3801 (an
Aramaic incantation bowl).

## The rejected-grain specimen

- `release/Kyprianos_Texts_24.07.2026.csv` — the Texts table's header and
  its KYP T45 record, byte-verbatim. Counted in `discovery_skips` (skipped
  by rule, with a note), never parsed.

## Re-cutting

Download the three files, check their sha256, split each into records at
every CR outside double quotes, and keep the header plus the records whose
`text_id` (texts) or `identifier` (manuscripts) is listed above.
