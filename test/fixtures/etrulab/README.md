# EtruLab fixtures — six CIE Vol. I EpiDoc records

Real records of the EtruLab Pilot Corpus (Francesca Ribezzi, EtruLab):
EpiDoc editions of Carl Pauli's Corpus Inscriptionum Etruscarum, Vol. I,
nos. 1–474. Retrieved **2026-12-24** from Zenodo record 25460388 (v0.1.1,
2026-12-20, DOI 10.5281/zenodo.25460388):

- `https://zenodo.org/api/records/25460388/files/CIE-I_tit.1_474_epidoc_xml.zip/content`
  (1,382,650 B; md5 `69af6011bd2240854ae283c20caa80a1`, Zenodo's published
  checksum; sha256
  `c0426b44bebc0114ca7aa2c54b84e5a5b6eb60595792a663a1b035608903f83e`, the
  adapter's pin). One top-level directory `epidoc_xml/` holding 425
  `CIE_<n>.xml` files and nothing else.

## License (verbatim)

The Zenodo record: `cc-by-4.0`. Each record's `availability`:

> Creative Commons Attribution 4.0 International (CC BY 4.0)
> Original structured metadata, English summaries, and TEI/EpiDoc XML
> encodings are licensed under CC BY 4.0; source epigraphic texts and
> printed facsimiles from C. Pauli, Corpus Inscriptionum Etruscarum, Vol.
> I (1893–1902), are in the Public Domain.

→ `license_class: attribution`.

## Delivery grains (every file the record serves)

| File | Grain | Taken? |
|---|---|---|
| `CIE-I_tit.1_474_epidoc_xml.zip` | 425 EpiDoc records, one per transcribed CIE number | TAKEN — one document per record |
| `CIE-I_tit.1_474.json` (945 KB) | the same 444 entries as structured JSON: the 425 plus 19 Pauli printed no reading for (`textVerified: ""`) | not fetched — the XML carries every field the adapter reads; the 19 have no text |
| `README.md`, `TECHNICAL_OVERVIEW.md`, `CITATION.cff` | documentation | not fetched |
| `qa_facsimile_interface.png`, `qa_transcription_interface.png` | screenshots of the project's review tools | not fetched |

The zip holds no other member, so there is no rejected grain on disk to
pin. Reconciliation: upstream advertises 444 inscriptions = 425 records +
19 without a printed reading; residue 0.

## Files (whole, byte-verbatim from the zip)

| File | Why this one |
|---|---|
| `CIE_3.xml` | Fiesole stone block: Pauli's face breaks as `<milestone unit="face">` (one with `break="no"` inside the word śpu‖ral), ligatures, illegible gaps; CIE 3 is not an open-etruscan row |
| `CIE_27.xml` | an editorial alternative in `div[@type="apparatus"]` (outside the edition), a lost gap and supplied letters |
| `CIE_88.xml` | a two-sided ossuary: `textpart subtype="side"` a and b; open-etruscan's CIE 88 reads Pauli's apparatus into the text |
| `CIE_116.xml` | a Latin epitaph (`xml:lang="la"`) |
| `CIE_169.xml` | a forgery (`note type="authenticity" subtype="forged"`), find region with `cert="low"` |
| `CIE_272.xml` | a Latin–Etruscan bilingual (`textLang mainLang="ett" otherLangs="la"`; the edition is tagged ett throughout) |

## Honest findings recorded here

- Full-release dry parse (2026-12-24): 425 documents / 721 passages, 0
  errors; languages ett 404, lat 20, und 1 (CIE 474, a forgery printed
  with no language).
- 313 of the 425 CIE numbers are also rows of the held open-etruscan
  source; only 39 read the same letters, 274 differ (open-etruscan's CIE
  rows are machine extraction, 67 tagged `ocr_failed` there). Distinct
  editions: nothing is skipped; each record names its counterpart.
- Every record's date is "Not specified" upstream; the descriptive
  metadata is model-extracted and not yet checked by hand (the records'
  own editorialDecl says so).
