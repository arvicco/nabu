# levy fixture

Retrieved 2026-12-28 from Zenodo record 24724900 (Levy's dictionaries –
digital edition, v1.3.0, 2026-12-01; Igor Mendel Itkin), file
`mitkin89/levy-dictionaries-1.3.0.zip` (20,419,306 bytes, md5
0dbb4711ba4574bb7ff2fd49a75bfd55 = the record's checksum; sha256
992a7285…cd9fc, the adapter's pin), via
https://zenodo.org/api/records/24724900/files/mitkin89/levy-dictionaries-1.3.0.zip/content

The tree is the zip as ZipFetch lands it (the single top directory
`mitkin89-levy-dictionaries-b18f487/` stripped). This README replaces the
deposit's own README.md (same path); `.zenodo.json` and
`dsl/levy-talmud-midrasch.dsl` are not copied.

Licence (LICENSE.md, copied whole): Levy's dictionaries and the
supplements of Fleischer and Goldschmidt are in the public domain; the
transcription, the structured data, the DSL files and the abbreviation
lists are CC BY 4.0. The text was read from page images with a language
model and is not proofread completely against the print (upstream's own
words in the record and README).

## Delivery grains (every grain the deposit serves)

| grain | file(s) | taken? |
|---|---|---|
| dictionary entry (JSON) | `data/levy-talmud-midrasch.json` (19,503 entries), `data/levy-targumim.json` (7,232 entries) | TAKEN — one shelf per file, one entry per element of `entries` |
| dictionary entry (DSL) | `dsl/levy-talmud-midrasch.dsl`, `dsl/levy-targumim.dsl` | rejected, skipped by rule — the same entries as ABBYY Lingvo DSL (specimen: `dsl/levy-targumim.dsl`, header + first card) |
| abbreviation list | `abbreviations/levy-talmud-midrasch.json`, `abbreviations/levy-targumim.json` | rejected, skipped by rule (both whole) |
| portrait | `portraits/levy.jpg`, `portraits/README.md` | rejected, skipped by rule (both whole) |
| documentation | README.md, README.de.md, LICENSE.md, CITATION.cff, .zenodo.json | rejected, skipped by rule (README.de.md, LICENSE.md, CITATION.cff whole) |

## The JSON cut

Both data files keep their `title` and a selection of real entries, each
element unchanged (the files re-serialized as upstream writes them:
`json.dumps(…, ensure_ascii=False, indent=0)`, which reproduces the full
upstream files byte for byte).

`data/levy-talmud-midrasch.json`, upstream positions (0-based) 7, 8, 10,
100, 101, 102, 218, 280, 2047, 2360:

- אָב II — "Vater, Ahn, Stammvater", three numbered senses, Tanakh,
  Mishnah, Bavli and Yerushalmi references;
- אָב III ch. — an Aramaic entry by Levy's "ch." label;
- אִיבָּא ch. — a short Aramaic entry citing Daniel 4:9;
- אַבְלוֹסְמוֹס — a Greek loan, one Bavli reference (Zevachim 94a);
- אבלושא — a bare see-entry ("s. אָכְלוּשָׁא.");
- אַבְמָכוֹס — a Yerushalmi reference and Goldschmidt's supplement;
- אַגָּנָא, אוֹגְנָא ch. — the label after a variant spelling;
- אדדם — "s. דדי ch.": a "ch." that names the pointer's target, not the
  entry (stays Hebrew);
- אוֹרִיכוּתָא, אוֹרְכוּתָא chald. — the long label, two heads;
- בַּד־, בִּיד־ — a prefix headword with a maqaf.

`data/levy-targumim.json`, upstream positions 0, 14, 101, 102, 882, 3743:
אָב I, the see-entry אַבְהָתָנָא, אִדְּרוֹן (Onkelos, Jonathan, Job Targum,
Bavli references and Fleischer's supplement), אֶדְרְעָא, אֶדְרַע (the
Fragment Targum, "J. II"), בֵּי קב׳, בֵּית קְבוּרְתָּא (four heads), and
מֵימְרָא, מֵימַר — the Targum's Memra, "1, Wort, Ausspruch" (the
transcription prints the first sense numeral with a comma).

Reconciliation (full v1.3.0 files, dry parse 2026-12-28): 19,503 + 7,232
entries = the record's "19,503 entries" and "7,232 entries"; heads
23,362 + 8,682 = the README's headword counts; 2,836 of the Talmud
dictionary's entries carry Levy's Aramaic label.
