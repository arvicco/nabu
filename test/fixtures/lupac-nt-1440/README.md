# lupac-nt-1440 fixtures

Four page files copied VERBATIM (whole, untrimmed) from three of the ten
zips of the Zenodo record 10619017 (DOI 10.5281/zenodo.10619017, v1.0.1,
"HTR Winter School 2023/2024 - Medieval Czech - New Testament of Martin
Lupáč (ONB Cod. 3304)"), retrieved 2026-12-28 from
`https://zenodo.org/api/records/10619017/files/<zip>/content`. Each zip's
md5 matched the record's own; the sha256 pins are in the adapter.

License: CC BY 4.0 on the record (license field `cc-by-4.0`). Attribution:
Michalcová, Spěváčková, Kramarić, Mikloš, Mizerová, Katscher, Filipová,
Pasáčková, Vassmar, Pěnkavová, Glaser, Vučičová.

## Delivery grains (every file of the record)

- Ten zips `<n>_<Name>_<folios>_<book>_pdf.zip`, one per transcriber, each
  ONE top directory of PAGE 2013 XML pages `pNNN.xml` — no image and no PDF
  despite the name. ACCEPTED: the text pages p002–p011 of each zip (ten
  folio sides; status FINAL).
- REJECTED (skipped by rule): `p001.xml`, present in five zips — the PDF
  export's cover, status NEW, no TextRegion. Specimen:
  `2_Leon_Glaser_51v-56r_Mk_L_pdf/p001.xml`.
- `CITATION.cff` (authors; a placeholder DOI): not fetched.
- The page images are the ÖNB's and are not in the deposit; there is no
  normalized-text export.

## Files (under `deposit/`, laid out as the fetch lands them in canonical)

- `1_Julie_Mizerova_1r-5v_Mt_pdf/p002.xml` — folio 1r, the opening of
  Matthew ("Matuṡ Ewangeta" with its abbreviation tag; "niha / vroze¬ /
  neho …", the painted K not keyed); two untyped columns, one empty line.
- `7_Daniel_Katscher_182v-187r_1T_pdf/p002.xml` — folio 182v, the opening
  of 1 Timothy: a typed `heading` region (the running head "Prwa / K∙
  Tymoteowi"), two `paragraph` columns, and an untyped one-line region
  carrying the manuscript's own foliation "182v".
- `2_Leon_Glaser_51v-56r_Mk_L_pdf/p006.xml` — folio 53v, a book boundary:
  the end of Mark and Jerome's preface to Luke ("Przedmluwa S Iero¬ /
  nyma nacztenie swa¬ / teho Lukaſſe").
- `2_Leon_Glaser_51v-56r_Mk_L_pdf/p001.xml` — the rejected cover stub.

Re-cut: download the zip named by the directory, copy these files from
its top directory unchanged.
