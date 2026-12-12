# cometa fixtures

Retrieved 2026-12-13 from Zenodo record 15300719 (COMETA : Corpus de
l'occitan médiéval comparatif et annoté: Provence et Languedoc, ed.
Marinus Wiedner, DOI 10.5281/zenodo.15300719, CC BY 4.0):

    https://zenodo.org/api/records/15300719/files/page-xml.zip/content
    (32,701,580 B, md5 baa078dede6d51abc813bf5a65e514a4 — the record's own)

## Delivery grains upstream serves

The record holds 51 files:

- `page-xml.zip`: ACCEPTED. Transkribus PAGE 2013 exports of all 17
  manuscripts, `page-xml/<folder>/page/<NNNN>_<image>.xml`, one file per
  page image (2,701 pages), beside each folder's `metadata.xml` and
  `mets.xml`.
- `<manuscript>.txt` (17): rejected, never fetched. They are plain-text
  exports of the same regions, blank lines between regions (checked
  2026-12-13: all 5,069 regions identical, apart from two that differ
  only by an empty line). They carry no page grain.
- `<manuscript>.pdf` (17): rejected, never fetched. These are the page
  images with the transcription, one PDF page per image (the adapter's
  `p<NNNN>` is that page).
- `<manuscript>.xlsx` (17) and `<manuscript>-verifié.xlsx` (4): rejected,
  never fetched. These are UD-UPOS token sheets, four checked by hand and
  the rest pre-annotated by the COLaF tagger. They are an annotation
  layer, not text.
- Inside the zip, `metadata.xml` and `mets.xml` (Transkribus document
  records: doc id, uploader, page file list) are skipped by rule.
  Specimens of both are pinned in this fixture.

## The trim

`page-xml.zip` here is a verbatim-member trim of the real zip: the selected
members' local headers, names and compressed data are copied byte for byte
and the central directory is rebuilt. Kept:

- `Harley_3041/`: whole (1 page, the tenso). It is a prose-regions
  manuscript and carries `metadata.xml` and `mets.xml`.
- `Latin_901/`: `metadata.xml`, `mets.xml`, pages 0001–0002 (the planctus;
  page 2 has two regions). It is a verse-lines manuscript.
- `BmC-34/`: `metadata.xml`, pages 0001–0002 (Flamenca). It is a
  verse-lines manuscript.
- `Français_25425/`: `metadata.xml`, page 0001 (the Crusade song). The
  folder name is in CP850 bytes (`Fran\x87ais`) and the page name has
  CP850 accents: this is the name-decoding specimen.

Re-cut recipe: download the zip above and keep the members whose names match
`page-xml/Harley_3041/`, `page-xml/Latin_901/(metadata.xml|mets.xml|page/000[12]_*)`,
`page-xml/BmC-34/(metadata.xml|page/000[12]_*)` and
`page-xml/Fran\x87ais_25425/(metadata.xml|page/0001_*)`. Copy those members
raw; do not unzip and re-zip, because the CP850 names cannot be written on
APFS.
