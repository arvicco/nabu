# dpd-forms fixture

A trimmed REAL cut of the Digital Pāḷi Dictionary's release database,
repacked as the release packs it (one member `dpd.db` in an xz tar).

Source: github.com/digitalpalidictionary/dpd-db, release
`v0.4.20261124` (published 2026-11-24), asset `dpd.db.tar.xz`
(171,320,116 bytes, sha256
2dc01e40edd32e61a0ce3236169de15e972275aee9fa032b2e40a1076eaaa267; one
member `dpd.db`, 2,339,303,424 bytes), retrieved 2026-12-25 from
https://github.com/digitalpalidictionary/dpd-db/releases/download/v0.4.20261124/dpd.db.tar.xz

License (repo LICENSE and the database's own `db_info.license`):
"Digital Pāḷi Dictionary / Copyright (c) Bodhirasa Bhikkhu /
SPDX-License-Identifier: CC-BY-NC-SA-4.0" — "CC BY-NC-SA 4.0".

## Delivery grains

The release serves one dictionary in twelve formats (see
test/fixtures/dpd/README.md). The form table reads `dpd.db.tar.xz`, and
inside it three tables: `lookup` (1,283,649 rows: one per form, with
the DPD headword ids, compound/sandhi splits and Sinhala, Devanagari
and Thai spellings — 459,581 rows with headwords, 724,415 with splits
only, the rest other help or abbreviation rows the table does not
keep), `dpd_headwords` (89,860 headwords; `lemma_1` read) and
`db_info` (the release version). The database's other tables (roots,
families, inflection templates, sutta info, bold definitions) are not
read.

## Cut

Every `lookup` row whose Sinhala spellings match a word of thirteen
Pāli passages of the tipitaka-lk fixture
(test/fixtures/tipitaka-lk/: kn-khp 2.5–2.14, atta-an-11 1.5, 1.8 and
21.13 — 42 distinct words), every row the splits of those rows name,
every `dpd_headwords` row those rows cite and `db_info` whole — 65
lookup rows (63 with headwords, 2 by split only: suttādivaṇṇanā and
mahāvihārādhivāsīnaṃ), 201 headwords. Rows and the three tables'
schemas byte-verbatim (copied by SQLite from the release database; no
column trimmed), then `VACUUM`. One word of 21.13
(තීහාධිකදියඩ්ඪසතප්පමාණමිති) is in no row: the specimen of a form
DPD does not list. Packed with `tar -cJf dpd.db.tar.xz dpd.db`
(sha256 c4eb0c244566d3cd39cf1048e478dcfb9a00137a9c3dc94287672d39003940d2).
Re-cut from the release asset the same way when the pin moves.
