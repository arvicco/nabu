# late-han-transcriptions fixtures

Trimmed real sample of Julien Baley's "Chinese Transcription of Buddhist
Terms in the Late Hàn Dynasty — Dataset" for the
`late-han-transcriptions` adapter tests.

- Retrieved: 2026-12-24
- Record: https://doi.org/10.5281/zenodo.14885154 (concept DOI
  10.5281/zenodo.7905399; published 2025-02-17; CHANGELOG head v1.7)
- File URL: https://zenodo.org/api/records/14885154/files/chinese_transcription_of_buddhist_terms_late_han%20%2B%20gandhari%20IPA%20%2B%20OC.csv/content
  (119,587 B, md5 7209dfce72b0c99b861cacbc2cbc2452 as the record states)
- Licence: the Zenodo record's licence field, `cc-by-4.0` (Creative
  Commons Attribution 4.0 International).
- Zenodo answered one plain request without a user agent with 403
  ("Access to this resource has been restricted due to unusual traffic
  from your network"); requests with a named agent were served.

## What the file is

The record's own description: "a compilation of Chinese transcriptions
of Buddhist terms produced by translators from the late Hàn period …
of the previous works of (Coblin, 1983), (Karashima, 2010), (Vetter,
2012), (Hill, Nattier, Granger, & Kollmeier, 2020) … To these were added
phonological reconstructions of the Chinese terms for late Hàn from
(Schuessler, 2009) and Middle Chinese from (Baxter & Sagart, 2014a), as
well as the Gandhari equivalents of Sanskrit and Pāli terms from (Baums
& Glass, 2002)." The accompanying Dataset Description.pdf defines the
columns: Chinese is "the Chinese word as found in the corpus"; Sanskrit,
Pāli and Gāndhārī are "the … word that is understood to be closest to
the Chinese transcription for the given passage". So a row is one
translator's transcription of one Indic word, with its passages; the
Chinese word is the headword and everything else is apparatus.

## Delivery grains (the record's three files)

| File | What it is | Taken? |
|---|---|---|
| `chinese_transcription_of_buddhist_terms_late_han + gandhari IPA + OC.csv` | the dataset: tab-separated despite the name, 18 columns, 409 rows | **taken** |
| `Dataset Description.pdf` | the column guide (quoted above) | not fetched (documentation) |
| `CHANGELOG.txt` | version notes v1.5–v1.7 | not fetched (documentation) |

## The trim (byte-verbatim lines, upstream order)

Upstream lines 1 (header), 2 ((屈/屋)[尼]然 — the text's reading and the
editor's emendation in brackets), 4–5 (三昧 and 佛, Ān Shìgāo), 25 (the
v1.5 Unicode repair 𨻗(⿰阝桑)𫕈(⿰阝󽝊)闍, with a private-use component),
77–78 (Kāng Mèngxiáng), 137 and 145 (三昧 and 佛, Lokakṣema), 283 (禪,
with a Gāndhārī form and an Excel-quoted English cell), 304–305
(般若波羅蜜 twice at one passage), 364, 410 (the last row). 13 rows.

## Whole-file census (2026-12-24)

409 rows: Ān Shìgāo 75, Kāng Mèngxiáng 54, Lokakṣema 280; every row has
a Chinese word and a translator; Sanskrit on 391, Pāli on 209, Gāndhārī
on 235, Gāndhārī IPA on 389, an English translation on 139; 12 rows give
none of Sanskrit, Pāli or Gāndhārī; "Spalte1" is empty throughout; one
translator/Chinese pair repeats (般若波羅蜜). 384 distinct Chinese words.

Expected first sync: 409 entries.
