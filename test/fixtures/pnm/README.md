# PNM fixtures — Persons and Names of the Middle Kingdom, version 6

Retrieved 2026-11-29 from the Zenodo record https://zenodo.org/records/15806808
(version 6, 2025-07-04; concept doi 10.5281/zenodo.1411391), the file
`Persons and Names of the Middle Kingdom Ver 6 2025-07-04.sql`:
58,885,974 bytes, md5 `fb705737c7b27456e9b50d578c3ea1f5` (the record's own
checksum), sha256
`40570dca524b15ede7f39b2ea6b7b6fb303885554679fb337ce06a364d532e80`.
A HeidiSQL dump of the MariaDB database, CRLF line endings, one row per
line. Licence: the record's cc-by-4.0; the site footer
(https://pnm.uni-mainz.de/info): "Copyright 2024 Alexander Ilin-Tomich.
Content licensed under CC BY 4.0, except for logos." — attribution.

## Upstream's delivery grains (the record's files)

| grain | what it is | the adapter |
|---|---|---|
| `… Ver 6 2025-07-04.sql` (58.9 MB) | the MySQL dump of the whole database | **taken — document = inscription, passage = attestation** |
| `… Ver 6 2025-07-04.ttl` (281.5 MB) | the Turtle export: the same database through the R2RML mappings | rejected by rule — a re-expression; specimen pinned |
| `spellings.tar` (180.2 MB) | PNG images of the spellings, drawn with JSesh | rejected by rule — images (the MdC codes ride the dump); specimen pinned |
| `… Ver 1–5 ….sql` | superseded releases | rejected by rule, not fetched |
| `pnm.owl`, `pnm.owl.ttl`, `pnm.r2rml6.ttl`, `Database structure.pdf` | the ontology, the R2RML mappings, the structure description | documentation, rejected by rule, not fetched |

Only the v6 dump is fetched. Inside it, an inscription with no attestation
(14 in the dump: objects catalogued for a royal name or as find context,
e.g. TT 316) mints no document and is counted in `discovery_skips`.

Reconciliation (whole-dump dry parse, 2026-11-29): 18,666 documents + 14
skipped by rule = the dump's 18,680 inscriptions; 60,478 passages + 10
attestations with neither a title nor a name = its 60,488 attestations; 0
errors. The record advertises no totals of its own (version 6 "adds 249
persons" to version 5).

## The trimmed dump

`record/` is the workdir the tests run against. Its `.sql` keeps every line
of the dump outside the `INSERT INTO` blocks byte-verbatim (the header, all
34 CREATE TABLE statements with their comments, the site's scratch-table
statements, the footer), and inside the blocks only the rows of five
inscriptions and the rows they join to — each kept row byte-verbatim except
that the last kept row of a block ends in the statement's `;` instead of
its `,`. Empty blocks are dropped.

| inscription | why |
|---|---|
| 2 — Louvre C 58 | 8 attestations: titles strings, spellings with classifiers, three dossiers, ten bonds (ChildOf, SpouseOf …); 13th Dyn.; no provenance, so the production place (Thebes) places it; two inventory numbers |
| 7 — Cairo CG 20538 | reign-dated (Amenemhat III) → the 12th Dynasty band; provenance Abydos; a generic (transliteration-only) spelling |
| 1993 — Cairo CG 20705 | 18th Dyn. before Amenhotep IV → nk; Esna, the place with a Pleiades id |
| 2647 — Louvre E 20908 | "SIP or early 18th Dyn." — a straddle: dated across both bands, no period facet |
| 3455 — TT 316 | the rejected inner grain: attests no person (skipped by rule) |

The joined rows: their attestations (14), spellings_attestations_xref (20),
spellings, personal_names, titles_att (22), titles, persons_attestations_xref
(5), persons, bonds (10), objects_inscriptions_xref, objects (5), inv_nos,
collections, biblio_refs (36), publications, and the places their names cite.

## The rejected-grain specimens

- `record/Persons and Names of the Middle Kingdom Ver 6 2025-07-04.ttl` — the
  first 12 lines of the Turtle export (four `has_title` triples), byte-verbatim
  from a range request.
- `record/spellings.tar` — the first three members of `spellings.tar` (the
  `spellings/` directory and two PNGs), byte-verbatim from a range request,
  closed with the tar end-of-archive blocks.

## Re-cutting

Download the dump, check its sha256, and keep the INSERT rows of the
inscriptions above and of every row they join to (by attestation, spelling,
name, title, person, object, inventory, collection, reference, publication
and place name); end each kept block with `;`.
