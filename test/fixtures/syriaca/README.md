# syriaca fixtures

Retrieved 2026-12-20 from the Syriaca.org TEI data repository
(https://github.com/srophe/syriaca-data, branch `master`, HEAD
05d74c295a59c7d7607829090a000fc2647944b6 of 2026-10-30; the old name
srophe/srophe-app-data redirects here). Every file is a WHOLE,
byte-verbatim copy kept at its upstream path, so this directory is a
workdir the adapter reads exactly as it reads `canonical/syriaca/`.

## Licence

No repository-wide licence file. Every record carries its own
`<licence>` in `publicationStmt/availability`, read over the whole tree
on 2026-12-20: places 3,339 CC BY 3.0 + 173 CC BY 4.0 (some records
carry both), persons 2,818 CC BY 3.0 + 225 CC BY 4.0, works 2,824 CC BY
3.0; no record without one. Wording: "Distributed under a Creative
Commons Attribution 3.0 Unported License" (4.0 likewise) → class
attribution.

## Delivery grains

Upstream serves one TEI file per authority record, under `data/`:

| grain | path | count | taken |
|---|---|---|---|
| place record | `data/places/tei/<n>.xml` | 3,485 | yes — the place index |
| person record | `data/persons/tei/<n>.xml` | 3,030 | yes — the person index |
| work record (hagiography, BHSE) | `data/works/tei/<n>.xml` | 1,840 | yes — the person card's works |
| work record (New Handbook of Syriac Literature) | `data/works/tei/nhsl/tei/<n>.xml` | 984 | yes — the person card's works |
| bibliography record | `data/bibl/` | 29,223 | no — not fetched (outside the sparse cone) |
| SPEAR factoids | `data/spear/` | 179 | no — not fetched |
| stray non-numbered file | `data/persons/tei/test` | 1 | no — skipped by the numbered-file rule |
| editor project files | `*.xpr` | 3 | no — not XML records |

The two work directories hold disjoint id ranges (1,840 + 984 = 2,824).

## Files

- `data/places/tei/78.xml` — Edessa: English, Syriac and Arabic names,
  a preferred and an alternate GPS point, a Pleiades URI.
- `data/places/tei/4027.xml` — a settlement that absorbed a deprecated
  record (`<idno type="deprecated">…/place/4074</idno>`).
- `data/places/tei/1266.xml` — Hanere: an English name only, no point.
- `data/persons/tei/10.xml` — Aphrahat: Syriac and English headwords,
  floruit 300–350, death 364, a VIAF URI; author of held documents.
- `data/persons/tei/1211.xml` — "Greek Doctors": a `personGrp`.
- `data/persons/tei/test` — the stray non-numbered file upstream keeps
  beside the records (a copy of record 10); the rejected grain.
- `data/works/tei/604.xml` — Julian Saba (text): a hagiography-catalogue
  work, author Ephrem (person 13).
- `data/works/tei/nhsl/tei/1.xml` — Genesis (Peshitta version): an
  anonymous work.
- `data/works/tei/nhsl/tei/8501.xml` — Aphrahat's Demonstrations.
- `data/works/tei/nhsl/tei/8503.xml` — Demonstration 1, part of 8501.
