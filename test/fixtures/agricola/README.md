# Agricola fixtures

Source: Mikael Agricolan teosten morfosyntaktinen tietokanta — the
Morpho-Syntactic Database of Mikael Agricola's Works (University of Turku,
Finnish department, with Kotimaisten kielten keskus / the Institute for
the Languages of Finland), distributed by Kielipankki in Korp: version 1.1,
urn:nbn:fi:lb-2019121803, metadata urn:nbn:fi:lb-2019121804, resource page
<https://www.kielipankki.fi/corpora/agricola/> (urn:nbn:fi:lb-2021051204).
Read through the anonymous Korp JSON API,
<https://www.kielipankki.fi/korp/api8/>. Retrieved 2026-12-23.

License: CC BY-ND 4.0 — Kielipankki's Korp configuration for every
Agricola corpus (github.com/CSCfi/Kielipankki-korp-corpus-config,
`corpora/agricola_*.yaml`), verbatim: `licence: { name: CC BY-ND 4.0 (PUB),
description: Creative Commons Attribution-NoDerivatives 4.0, urn:
urn:nbn:fi:lb-2021120231 }`, `iprholder: Turun yliopisto; Kotimaisten
kielten keskus`. The resource page: "All versions of this resource are
available publicly (PUB)."

## Upstream grains

| Grain | Where | Taken? |
|---|---|---|
| corpus — AGRICOLA_<WORK>, nine works (522,237 tokens, 38,222 sentences) | corpus_info | the harvest unit (`texts/<CORPUS>/`) |
| older builds — AGRICOLA_V1_<WORK>, AGRICOLA_TEST_<WORK> | corpus_info | **not taken**: superseded and test builds of the same works; a landed directory of them counts as unrecognized |
| text file — `text_filename`, 73 (a Bible book, a preface `_ap`, a register `_r`, a work whole) | the `text` structure | **yes: the document** |
| paragraph — `paragraph_id` (= `div_id`; a verse in the scripture works) | the `paragraph` structure | **yes: the passage** |
| Korp sentence — `sentence_id`, numbered within its paragraph | the `sentence` structure | folded into its paragraph |
| `sentence_biblia` (Bible verse), `sentence_loc` (edition volume-page) | the `sentence` structure | `refs` and `page` |
| clause — `clause_id`, `clause_type`, `clause_depth` … | the `clause` structure | not taken: sub-sentence spans the kwic rows do not carry as token ranges (declared coarse) |
| token — word, lemma, lemmacomp, pos, nrm, type, mrp, fun, com, tunit, lex | positional attributes | word is the text; the rest the `tokens` layer (lex, lemma + POS code, dropped) |

The rejected grain is a corpus version, not a document: its specimen is
the discovery-skips test's `AGRICOLA_V1_ABCKIRIA` directory.

## Files

- `korp/corpus_info.json` — the real `corpus_info` response for
  AGRICOLA_ABCKIRIA + AGRICOLA_MESSU, verbatim.
- `korp/query_abckiria_0-1.json`, `korp/query_abckiria_2-3.json`,
  `korp/query_messu_0-1.json` — real `query` responses (cqp
  `<sentence> []`, `default_context` "1 sentence", every attribute and the
  adapter's struct list, two sentences each), verbatim. The fetch tests
  RESTATE the totals (127 / 1,037 recorded) to the four / two served.
- `texts/<CORPUS>/<stem>.jsonl` — three texts in the KorpFetch landing
  shape with every attribute verbatim (`elide_equal: false`), built from
  real kwic rows recorded the same day:
  - `AGRICOLA_ABCKIRIA/abc_GM.jsonl` — the first 40 of 127 sentences of
    the Abckiria (1543).
  - `AGRICOLA_SEWSITESTAMENTI/1kor_GM.jsonl` — 30 sentences from corpus
    sentence 500 (1 Corinthians 7:19 onward, 1548).
  - `AGRICOLA_RUCOUSKIRIA/rk_GM.jsonl` — the first 40 of 7,426 sentences
    of the Rucouskiria (1544): the calendar, with Latin-typed tokens
    (`Nonat`, `Iduset`) and compound-tense marks.
