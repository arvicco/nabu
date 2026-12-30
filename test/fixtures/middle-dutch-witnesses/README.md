# middle-dutch-witnesses fixtures

Retrieved 2026-12-30 from Zenodo record 15064631 (SofieMoors/controlcorpus:
Witnessing Middle Dutch Textual Traditions. Diplomatic Transcriptions of
Dietsche Catoen, Scolastica, and Karel ende Elegast, v1, 2025-03-21, DOI
10.5281/zenodo.15064631; the description and README say CC BY-SA, the
record's license field cc-by-4.0):

    https://zenodo.org/api/records/15064631/files/SofieMoors/controlcorpus-v1.zip/content
    (8,477,837 B, md5 021b05ee23e93ff1017784a01570728e — the record's own)

## Delivery grains upstream serves

The record serves one file, a git archive of the repository: 525 files
(and 151 directory entries) under `SofieMoors-controlcorpus-19898df/`, one
folder per work (`dietschecatoen`, `karelendeelegast`, `scolastica`).

- `<work>/data/xml/xml_<sigil>.xml` (48: 19 + 14 + 15): ACCEPTED — one MVN
  TEI file per witness (manuscript or print), the document grain; its
  `<l n>` verses are the passages.
- `<work>/data/plain_txt/` (48): text exports generated from the xml (no
  folio or line, abbreviations unexpanded). Skipped by rule; specimen
  `karelendeelegast/data/plain_txt/V.txt` pinned here.
- `<work>/data/rich_txt/` (101): the editors' working transcriptions with
  inline markup (`&2ra&`, `en(de)`, `[...]`), from which the xml is
  generated. Skipped by rule; specimen `karelendeelegast/data/rich_txt/txt_V.txt`.
- `<work>/data/tmp/` (55): the export notebook's intermediate copies of the
  xml. Skipped by rule; specimen `karelendeelegast/data/tmp/tmp_xml_V.xml`.
- `<work>/data/xml/charDecl/`, `simplehtml.html`, `simple.html` (7): the MVN
  character declaration and HTML previews. Skipped by rule; specimens
  `karelendeelegast/data/xml/charDecl/charDecl.xml` and `.../simplehtml.html`.
- `<work>/data/html/` (192), `xlsx/` (3, the synoptic tables), `viz/` (9,
  plots), `mvn/` (48, the encoding framework), `<work>/scripts/` (12
  notebooks), `README.md`, `.gitignore`: skipped by rule; `README.md` pinned.

## The trim

`controlcorpus-v1.zip` here is a verbatim-member trim of the real zip: the
selected members' local headers, names and compressed data are copied byte
for byte and the central directory is rebuilt (directory entries dropped).
Kept, besides the specimens above:

- `karelendeelegast/data/xml/xml_A.xml`: the Delft incunable (1486–1488),
  whole — the opening, abbreviations, two wholly damaged verses.
- `karelendeelegast/data/xml/xml_F.xml`: the 's-Hertogenbosch fragment, two
  verses marked missing.
- `karelendeelegast/data/xml/xml_V.xml`: the Vercelli fragment, whose typed
  date is half filled (notBefore 1325, notAfter empty; wording 1375).
- `dietschecatoen/data/xml/xml_Br.xml`, `xml_M.xml` (two distichs written
  twice), `xml_d1.xml` (an undated print: the censor's approbation, four
  holding copies).
- `scolastica/data/xml/xml_O.xml`: a Rijmbijbel witness with no origin and
  deleted letters.

Re-cut recipe: download the zip above and keep the members whose names match
`[^/]+/(README\.md|karelendeelegast/data/xml/xml_(A|V|F)\.xml|dietschecatoen/data/xml/xml_(Br|M|d1)\.xml|scolastica/data/xml/xml_O\.xml|karelendeelegast/data/(plain_txt/V\.txt|rich_txt/txt_V\.txt|xml/charDecl/charDecl\.xml|xml/simplehtml\.html|tmp/tmp_xml_V\.xml))`;
copy them raw and rebuild the central directory.
