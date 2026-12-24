# marcion-crum fixtures

Retrieved 2026-12-24 from
https://downloads.sourceforge.net/project/marcion/1.8/marcion-1.8.3-2-src%2Bdata.tar.bz2
(Marcion 1.8.3, the program's last release; 179,277,641 bytes, sha256
f801f501e2b037689e1a8e4a0a67fd899f48b1841ee131fe54310f4754534de2).
Licence: GPL v2 — the SourceForge project page reads "GNU General Public
License version 2.0 (GPLv2)"; every source file's header reads "Marcion
Copyright (C) 2009-2016 Milan Konvicka. This program is free software; you
can redistribute it and/or modify it under the terms of the GNU General
Public License as published by the Free Software Foundation; either version
2 of the License, or (at your option) any later version."; the data ships
in the same archive with `marcion-data/data/GPLv2.txt`.

## Delivery grains (everything upstream serves)

SourceForge serves one file per release; the adapter takes the 1.8.3
`src+data` archive. Inside it (882 members):

| member | what | adapter |
|---|---|---|
| `marcion-data/data/backup/cop-3357-8977-3.msql.bz2` (363,432 bytes; 3.7 MB unpacked) | Marcion's backup dump of the Crum tables: `coptwrd` 3,357 articles, `coptdrv` 8,977 derivative rows | TAKEN — extracted to `crum/cop-3357-8977-3.msql` |
| `marcion-data/data/GPLv2.txt` | the licence text | extracted beside it, SKIPPED BY RULE |
| `marcion-data/mysql/data/marcion/coptwrd.*`, `coptdrv.*` | the same two tables as MyISAM files of the bundled server | REJECTED — binary duplicate (every word and meaning field of the dump's 12,334 rows is in them) |
| `marcion-data/data/djvu/Crum.djvu`, `mysql/…/crum_index.*` | the scanned printed dictionary and Marcion's page index into it | REJECTED — page images |
| `marcion-data/data/backup/*/…msql.bz2`, `mysql/…/dict_*`, `library/` | other dictionaries, Bibles and the Coptic text library | REJECTED — not Crum |
| `*.cpp`, `*.h`, `*.ui`, fonts, icons | the program | REJECTED |

Only the dump and the licence are extracted; the rejected members never
reach the workdir, so the archive itself stands as their specimen (it is
fetched into `archive/` and skipped by rule — too large to pin here).

## The trims

- `crum/cop-3357-8977-3.msql` — the real dump cut by line: the DDL (lines
  1–37) and every row of eleven articles with every derivative row filed
  under them, in dump order (source lines 1–38, 41, 46, 129, 135, 137–138,
  140–141, 565, 1524, 3395–3398, 3400–3401, 3482, 3815–3818, 5343–5348,
  5951–5954, 6399, 6401–6406, 6677–6682, 8482–8490, 9706–9713,
  10238–10246, 10727–10731, 11228–11229, 12208). The articles: ⲟⲩⲟⲉⲓⲛ
  (key 1: seven dialects, O and NH forms, a Nag Hammadi link note, nested
  derivatives under a section header), ⲥⲱⲧⲉ (4: two section headers),
  ϣⲱⲡ (9: nested rows, "―" and "c" derivatives), ⲁⲓⲁⲓ (92: the
  qualitative), ⲁⲉⲓⲕ (98: "ⲉⲣ ⲁ." abbreviations), ϩⲟ(ⲉ)ⲓⲛⲉ (100: an
  optional letter, a text note), ϩⲓⲏ (101), ⲕⲉ (103), ϣⲟⲛⲧⲉ (104), ⲁⲩⲉⲓⲛ
  (538: an escaped quote), ⲥⲧⲣⲧⲣ (1504: the rare Fb siglum). 116 lines:
  11 coptwrd rows and 68 coptdrv rows (5 section headers).
- `crum/GPLv2.txt` — the whole file, verbatim.
