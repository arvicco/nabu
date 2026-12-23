# tischendorf fixtures

Real samples of Tischendorf's eighth edition with morphology, version 2.8,
retrieved 2026-12-23 from the release repository
https://github.com/morphgnt/tischendorf-data at commit
`795f2f4f9fe7cb98bf8736b0c5cb59c43aa9c32e` ("Release version 2.8.",
2019-02-05), raw files
`https://raw.githubusercontent.com/morphgnt/tischendorf-data/<commit>/<path>`.
The tree mirrors upstream's paths, as the sparse fetch lands them in
`canonical/tischendorf/`. The development repository
(https://github.com/morphgnt/tischendorf) holds Beta-code files and code
only; its README sends readers to the release repository.

## Licence

`word-per-line/2.8/README.txt`: "This text and its analysis are in the
Public Domain. Copy freely."; `README-short.txt`: "The text and its
analysis are in the Public Domain. Copy freely."

## Delivery grains upstream serves

- `word-per-line/<version>/Unicode/<BOOK>.txt` for versions 1.1–2.8 —
  version 2.8 **accepted as the document** (27 books, one word per line);
- `word-per-line/<version>/BETA/<BOOK>.txt` — rejected (the same words in
  Beta code);
- `word-per-line/<version>/README.txt`, `README-short.txt`, `parsing.txt`
  — rejected (documentation);
- older versions (1.0–2.7) and `OSIS-XML/2.8/tischendorfmorph.OSIS.xml`
  (the same words in one OSIS file) — never fetched;
- the root `README.md` — fetched, rejected (documentation). This fixture
  README stands at that path and is counted in its place.

## Files here

- `Unicode/3JO.txt`, whole (15 verses).
- `Unicode/MR.txt`: Mark 1:1–8, byte-identical lines (CRLF kept).
- `Unicode/JOH.txt`: John 7:52–8:12, byte-identical lines — the edition
  prints 7:53–8:11 twice, first unaccented, then accented; both runs are
  here.
- One specimen per rejected grain: `BETA/3JO.txt`, `README.txt`,
  `README-short.txt`, `parsing.txt` (whole). The adapter test asserts
  these four and the root README are skipped by rule.

## Reconciliation

Upstream advertises no counts. A dry parse of all 27 Unicode files
(2026-12-23): 137,711 word lines, 7,939 distinct verses, plus the 12
verses of the pericope's first form = 28 documents / 7,951 passages /
137,711 tokens; 11 words carry a qere differing from the printed word.
