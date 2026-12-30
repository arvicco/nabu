# antwerp-deeds fixtures

Retrieved 2026-12-30 from Zenodo record 23840544 (The Little Hands of
Antwerp: Unsupervised Writer Identification in a Visual Corpus of
Vernacular Aldermen Deeds (ca. 1300-1350) — code, data and model, Mike
Kestemont et al., v1.0.1, DOI 10.5281/zenodo.23840544, CC BY 4.0):

    https://zenodo.org/api/records/23840544/files/transcriptions.zip/content
    (2,589,256 B, md5 5af28c755acd17eee8bcdaaa188d4fed — the record's own)

## Delivery grains upstream serves

The record holds eight files:

- `transcriptions.zip`: ACCEPTED. 940 members:
  - `deeds-page/deeds-page/NNNN_DD_MM_YYYY-NN.xml` (470): Transkribus
    PAGE 2013 exports, one page per deed image. ACCEPTED — the document
    grain (one deed); passages are its text regions. One page (0468) carries
    no line text at all and is skipped by rule; its specimen is pinned here.
  - `deeds-txt/deeds-txt/<same stem>.txt` (470): plain-text extractions of
    the same lines, made by the record's analysis notebook; no region or
    line grain. Skipped by rule; one specimen is pinned here.
- `images-deeds.zip` (2.3 GB), `images-flanders.zip` (1.5 GB): the deed
  photographs (Public Domain Mark). Never fetched.
- `checkpoint_20-03-2026.pth`, `embeddings_20-03-2026.npz`,
  `clustering.zip`, `umap_hdbscan.html`: the trained model, the document
  embeddings, the writer clustering and its interactive plot. Never fetched.
- `little-hands-code.zip`: the code and notebooks. Never fetched by the
  adapter; read once at fixture time for its README (the HTR model and its
  error rate) and `data/exclude.txt` (the eight damaged or illegible deeds,
  transcribed into the adapter's `EXCLUDED`).

## The trim

`transcriptions.zip` here is a verbatim-member trim of the real zip: the
selected members' local headers, names and compressed data are copied byte
for byte and the central directory is rebuilt. Kept:

- `0001_01_01_1332-01.xml`: a deed dated 1 January 1332 (its own clause
  says 1331 — the Easter-style year); one line carries an `unclear` tag.
- `0005_01_02_1341-01.xml`: the deed of the eve of Candlemas 1340/1341;
  a word split across a line end ("vier-" / "tech").
- `0450_XX_XX_1347-01.xml`: a damaged deed dated to the year only, two text
  regions, on upstream's exclusion list; its text is raw machine reading.
- `0468_22_02_1331-01.xml`: the blank page (every line empty) — the
  skipped-by-rule specimen.
- `deeds-txt/deeds-txt/0005_01_02_1341-01.txt`: the rejected grain's
  specimen.

Re-cut recipe: download the zip above and keep the members whose names match
`deeds-page/deeds-page/(0001_01_01_1332-01|0005_01_02_1341-01|0450_XX_XX_1347-01|0468_22_02_1331-01)\.xml`
and `deeds-txt/deeds-txt/0005_01_02_1341-01\.txt`; copy them raw and rebuild
the central directory.
