# krauss-lehnwoerter fixture

Retrieved 2026-12-28 from Zenodo record 24724901 (Samuel Krauss – digital
edition, v1.3.0, 2026-12-01; Igor Mendel Itkin), file
`mitkin89/krauss-works-1.3.0.zip` (17,155,677 bytes, md5
ac6ab44479053b25d0b8441cfe2eb0b7 = the record's checksum; sha256
b306e8b9…9bc2, the adapter's pin), via
https://zenodo.org/api/records/24724901/files/mitkin89/krauss-works-1.3.0.zip/content

The tree is the zip as ZipFetch lands it (the single top directory
`mitkin89-krauss-works-dc41ed5/` stripped). This README replaces the
deposit's own README.md (same path); `.zenodo.json` and 74 of the 75
figures are not copied.

Licence (LICENSE.md, copied whole): Krauss's works and Löw's notes are in
the public domain; the transcriptions, structured data, DSL files,
figures as extracted and lists are CC BY 4.0. The text was read from
page images with a language model and is not proofread completely
against the print (upstream's own words).

## Delivery grains (every grain the deposit serves)

| grain | file(s) | taken? |
|---|---|---|
| loanword entry (JSON) | `lehnwoerter/krauss-lehnwoerter-2.json` (6,329 entries) | TAKEN — one shelf, one entry per element of `entries` |
| loanword entry (DSL) | `lehnwoerter/krauss-lehnwoerter-2.dsl` | rejected, skipped by rule (specimen: header + first card) |
| abbreviation list | `lehnwoerter/abbreviations.json` | rejected, skipped by rule (whole) |
| Talmudische Archäologie text | `talmudische-archaeologie/talmudische-archaeologie.json`, `.md` | rejected, skipped by rule — modern scholarly prose (specimens: the JSON with its first section, the Markdown to the start of § 2) |
| Archäologie index | `talmudische-archaeologie/register.json` (11,727 entries in the dictionary shape), `register.dsl` | rejected, skipped by rule — a subject index of the handbook (specimens: the first two entries; header + first card) |
| Archäologie bibliography | `talmudische-archaeologie/bibliography.json` | rejected, skipped by rule (specimen: the first three titles) |
| Archäologie figure | `talmudische-archaeologie/figures/*.jpg` (75) | rejected, skipped by rule (specimen: `9d09443126ba.jpg`, the smallest) |
| portrait | `portraits/krauss.jpg`, `portraits/README.md` | rejected, skipped by rule (both whole) |
| documentation | README.md, README.de.md, LICENSE.md, CITATION.cff, .zenodo.json | rejected, skipped by rule |

## The JSON cut

`lehnwoerter/krauss-lehnwoerter-2.json` keeps its `title` and five real
entries, each element unchanged (re-serialized as upstream writes them,
`indent=0`), upstream positions 35, 200, 201, 668, 4458:

- *אבטא u. אבטי — Krauss's starred form and a pointer link;
- אוורדימם — a bare pointer to אבירודימום;
- אוורים — transliteration, Greek ὡραῖος, a Yerushalmi folio reference;
- אכסדרא, אכסדרה — ἐξέδρα, three numbered senses, Mishnah, Bavli and
  Yerushalmi references;
- סנהדרין — συνέδριον, references to Mishnah, Bavli and Midrash Rabbah.

Reconciliation (full v1.3.0 file, dry parse 2026-12-28): 6,329 entries =
the record's "6,329 entries"; 7,336 heads.
