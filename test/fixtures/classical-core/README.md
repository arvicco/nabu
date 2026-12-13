# Classical-core witness fixtures

Extra real witness files for `test/classical_core_axes_test.rb`, the
end-to-end test of the classical core's kind and date axes. They are kept
apart from each source's own fixture tree so that the adapters' own tests
(document counts, discovery skips) are unaffected; the test copies them
beside the source's fixtures in a temporary directory before loading.

## diorisis/

Two WHOLE files of the Diorisis Ancient Greek Corpus, figshare v1 (2018,
DOI 10.6084/m9.figshare.6187256.v1), byte-verbatim. Copied 2026-12-13 from
this box's `canonical/diorisis/`, the extraction of the figshare zip the
Diorisis adapter pins by sha256 (`fb32b7ff…`; see
`test/fixtures/diorisis/README.md` for the download and its md5 check).
Licence in-file: Creative Commons Attribution-ShareAlike 3.0 United States.

- `Hymns (0013) - Hymn 14 to the Mother of the Gods (014).xml` — 14 KB,
  2 sentences; xenoData genre Religion / subgenre Hymns, creation date
  -650. sha256 `c9ab4f6fc5c2038685eb1f5101935884a2d79b2078024d5fc30f98ba5b4d9da5`.
- `New Testament (0031) - 2 John (024).xml` — 63 KB, 15 sentences;
  genre Religion / subgenre Theology (upstream files the New Testament
  letters under Theology), creation date 90.
  sha256 `866d4891bef790a5c8d5750ab198f678fbe1eaed5144c4a142b8a00a286bef5b`.

They are the witnesses for two of the perseus-greek fixture editions
(tlg0013.tlg014 and tlg0031.tlg024), which no other fixture's witness
covers. The delivery grain is the source's own: one file per work.
