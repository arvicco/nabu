# LatinNow fixtures

Whole real rows cut byte-for-byte from three tables of the LatinNow
project's data release, under their upstream paths:

- Repository: <https://github.com/LatinNow/LatinNowProjectData>, branch
  `main`, commit `d89def076efda0ccb8ef4dcbbc2309ff1649cc16` (2026-01-12),
  readme "Version History: 0.1 Initial Release".
- Retrieved: 2026-12-13 by a shallow git clone.
- Licence (readme.md, verbatim): "The data released in this repository is
  licensed under the Creative Commons Attribute License (CC-BY-4.0)".
  Authors: Alex Mullen, Scott Vanderbilt, Anna Willi, Pieter Houten,
  Simona Stoyanova (University of Nottingham).

Files:

- `LatinNowDB tables/latnow_inscrobj.txt` — the header and 20 of the
  129,502 inscribed-object rows (the documents' table, 29,595,962 B).
- `LatinNowDB tables/latnow_place.txt` — the header (with upstream's
  leading BOM) and the 20 place rows those objects name (of 13,544).
- `LatinNowDB tables/latnow_inscrobj_rel_identifier.txt` — the header and
  every identifier row of those 20 objects (52 of 279,224).

The recipe: keep the header line, then every line whose first field (the
objects and places tables) or second field (the identifier table) is one
of the chosen ids, in upstream order for the side tables.

## Delivery grains

Upstream serves one relational database in several grains:

- the inscribed-object row (`latnow_inscrobj.txt`) — TAKEN as the document;
- the place gazetteer row (`latnow_place.txt`) — joined for the Pleiades,
  TM, GeoNames and Wikidata refs, never a document;
- the per-object link tables (`latnow_inscrobj_rel_identifier.txt` —
  joined for the cross-database ids; `_place`, `_attribute`, `_bibl_ref` —
  not read: the object row already flattens their vocabularies);
- the original EAGLE source rows (`latnow_source.zip` and its `_attribute`,
  `_place`, `_bibl_ref`, `_identity`, `_rel_identifier` tables) — the
  pre-revision import, not read;
- vocabulary tables (attribute, certainty, place association, zones …), a
  MySQL DDL (`LatinNowDB.sql`), a schema PDF;
- the GIS layers (`GIS layers/*.geojson`) — map layers, not read.

## Rejected rows (each pinned here, each skipped by rule)

- `100001` — collection EDCS (held first-party as edcs);
- `100014` — collection EDH (held first-party as edh);
- `100003` — collection RIG (held first-party as riig; every RIG row carries
  its RIIG id);
- `280001` — Hesperia, no text in the release (as all 1,835 Hesperia rows);
- `118150` — HEpOnl text `?` (no letter: text not given);
- `119774` — HEpOnl text `GR` (HEp's placeholder for an untranscribed
  Greek text).

## Accepted rows

RIB (New) `300066` (the Lympne altar of L. Aufidius Pantera, uncertain
date), `300002`, `300262` (Latin and Old English); HEpOnl `117638`,
`172478` (Iberian), `175259` (Celtiberian tessera), `205068` (Tartessian);
PETRAE `100006`; Lupa `117367`; IGEP `282141` (Greek and Latin, the
export's `\n` escapes); Gallo-Latin `161558`; LatNow `157519` (Greek);
Etruscan-Mullen & Salomon `219625` (the Pech Maho lead); and `154887`
(the Tolsum tablet, a blank collection).

## Census (the whole table, 2026-12-13)

129,502 rows = 37,106 documents + 88,420 held (EDCS 67,053, EDH 20,940,
RIG 427) + 3,650 without a text + 278 without a letter + 48 GR
placeholders.
