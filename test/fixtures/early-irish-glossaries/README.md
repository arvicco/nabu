# early-irish-glossaries fixtures

Four of the eighteen TEI files of *Early Irish Glossaries Database: XML
archive* (Paul Russell, Pádraic Moran, Sharon Arbuthnot), Zenodo record
8262354 (concept 8262353; doi 10.5281/zenodo.8262354, 2023-08-18), each a
line-verbatim TRIM:

https://zenodo.org/api/records/8262354/files/<siglum>.xml/content

Retrieved 2026-12-13; every file's Zenodo md5 verified. Full sizes: Y.xml
378,953 B (1,300 entries), H1a.xml 149,012 B (1,244), D1.xml 116,910 B
(646), OM2.xml 23,777 B (133).

Licence: the Zenodo record's license field `cc-by-4.0` (Creative Commons
Attribution 4.0 International); the project's downloads page
(www.asnc.cam.ac.uk/irishglossaries/downloads.php): "Any use of the text
should be appropriately acknowledged." These files are redistributed under
that licence.

## Delivery grains

- The Zenodo XML archive: 18 TEI files, one per manuscript version (Sanas
  Cormaic Y, H1a, H1b, K, B, L, La, M; Dúil Dromma Cetta D1–D4;
  O'Mulconry's Glossary OM1–OM4; Loman; Irsan) — TAKEN, each file a
  document, each `<p xml:id>` entry a passage.
- A separate Zenodo archive of PDF renderings of the same transcriptions —
  not taken (a rendering of the same text).
- The project site's downloads page serves the same XML, its RELAX NG
  schema and transcription notes (PDF) — the XML is the same text; the
  schema and notes are documentation.
- The site's concordance tables (cross-version entry alignment) live in
  its database and are not part of the archive.

## The trim

Every line before the first `<p xml:id=…>` (the XML declaration, the
internal DTD subset with the two ao-ligature entities, the teiHeader, the
opening `<div>`) and every line from the closing `</div>` on are kept
verbatim; of the entries only these `<p>` blocks are kept, byte-for-byte:

- `Y.xml` — Y.1, Y.2, Y.20 (a `<cb n="col. 4"/>`), YAdd.82 (an additional
  entry, interleaved in file order), Y.292a (an inserted number), Y.301
  (two headwords, both marked Pictish), YAdd.1301 (the file's last entry)
- `H1a.xml` — H1a.1, H1a.2, H1a.1116: headword-only entries ending in
  `<gap extent="rest of entry" reason="sampling"/>`; the header's title
  reads "version H1b" (upstream's own slip)
- `D1.xml` — D1.1, D1.44 and D1.513 (`<supplied>`), D1.641 (a `<note>`)
- `OM2.xml` — OM2.1, OM2.5-6 (a joint number; a `<del>`), OM2.37 (a
  `<cb>`), OM2.50 (the `&aolig;` entity), OM2.137 (the file's last entry)

19 entries in 4 versions.
