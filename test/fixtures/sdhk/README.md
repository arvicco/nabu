# sdhk fixtures

Retrieved 2026-12-08 from Språkbanken Text's download shelf,
`https://sprakbanken.se/nedladdningar/sdhk-<part>.xml.bz2` — the URL each
part's metadata record names (github.com/spraakbanken/metadata,
`yaml/corpus/sdhk-*.yaml`, `downloads`; every record: `license: CC-BY-4.0`,
origin "Från Riksarkivet" — Svenskt Diplomatariums huvudkartotek).

## Delivery grains upstream serves

Each part's record lists three downloads/interfaces:

- the corpus file `sdhk-<part>.xml.bz2` — Korp XML: `<corpus>` → `<text id
  lang place date datefrom dateto …>` (one charter; no title) → `<sentence
  id>` → `<w>` tokens (no paragraph layer, no annotation attributes) —
  **TAKEN**: document = one charter, passage = one sentence;
- a token-frequency list `stats_SDHK-<PART>.txt.zip` — derived counts, no
  text: not taken;
- the Korp search interface — not a download: not taken.

Within the taken grain one PART is rejected: `sdhk-ovrigt` (157 charters) is
fetched but every charter skips by rule — 107 carry no language label, the
other 50 carry 16 labels, most naming two languages ("latin + svenska
(översättning)", "danska?", "svenska el. danska"). Its pinned specimen is
`sdhk-ovrigt/` below.

## Files (lines verbatim upstream, cut by charter and sentence, stored uncompressed)

The adapter reads `<part>.xml.bz2`; a plain `<part>.xml` (these trims) is read
as is.

- `sdhk-latin/` — SDHK 145 (832, `datefrom="8320101"`: a three-digit year,
  sentences 1–2) and SDHK 147 (Aachen, 834-05-15, sentence 1).
- `sdhk-svenska/` — SDHK 926 (Gällkvist, 1273; its one sentence).
- `sdhk-tyska/` — SDHK 3635 (Stafsclenorsunde, 1329-07-28, sentence 1).
- `sdhk-norska/` — SDHK 2104 (Tönsberg, 1305-05-31; its one sentence, with
  the editor's "Se föregående N:o 1754" inline).
- `sdhk-ovrigt/` — SDHK 5106 ("latin + svenska (översättning)", sentence 1):
  the rejected part's specimen.

## Whole-corpus dry parse through the adapter (2026-12-08)

| part | charters = documents | sentences = passages | dates | with place |
|---|---|---|---|---|
| sdhk-latin | 8,087 | 112,455 | 832–1526 | 5,925 |
| sdhk-svenska | 3,592 | 29,689 | 1208–1512 | 2,807 |
| sdhk-tyska | 397 | 7,494 | 1312–1424 | 280 |
| sdhk-norska | 93 | 884 | 1285–1501 | 80 |
| **loaded** | **12,169** | **150,522** | 0 undated | 9,092 |
| sdhk-ovrigt | 157 skipped by rule | (1,110) | 1287–1455 | — |

12,326 charters upstream = 12,169 documents + 157 skipped by rule, 0 errors,
0 unrecognized. SDHK numbers are unique across all five parts.
