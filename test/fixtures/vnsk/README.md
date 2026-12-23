# VNSK fixtures

Source: Varhaisnykysuomen korpus — the Corpus of Early Modern Finnish,
Kotimaisten kielten keskus (Institute for the Languages of Finland, Kotus),
distributed by Kielipankki (the Language Bank of Finland) in Korp: Korp
version urn:nbn:fi:lb-2016081203, metadata urn:nbn:fi:lb-20140730147,
resource page <https://www.kielipankki.fi/corpora/vnsk/>
(urn:nbn:fi:lb-2021050704). Read through the anonymous Korp JSON API,
<https://www.kielipankki.fi/korp/api8/>. Retrieved 2026-12-23.

License: EUPL v1.2 — Kielipankki's Korp configuration for every VNSK
corpus (github.com/CSCfi/Kielipankki-korp-corpus-config,
`corpora/vnsk_*.yaml`), verbatim: `licence: { name: EUPL v. 1.2,
description: Euroopan unionin yleinen lisenssi v. 1.2 (EUPL), urn:
urn:nbn:fi:lb-2024082108 }`. The resource page: "All versions of this
resource are available publicly (PUB)."

## Upstream grains

| Grain | Where | Taken? |
|---|---|---|
| corpus — 93 subcorpora VNSK_AEJMELAEUS … VNSK_YKSITT (10,015,396 tokens, 780,812 sentences) | corpus_info | the harvest unit (`texts/<CORPUS>/`) |
| text — `text_source`, 783 (struct_values census) | the `text` structure | **yes: the document** (`texts/<CORPUS>/<source stem>.jsonl`) |
| paragraph — `paragraph_id` (`p3` on most texts: the whole body) | the `paragraph` structure | not taken — no segmentation |
| `sentence_n` — the corpus's own code (chapter / poem / item key) | the `sentence` structure | **yes: the passage** (a run of one code) |
| Korp sentence — `sentence_id` | the `sentence` structure | folded into its code's run; the passage itself where a text's code never changes (the lexicons) or is absent (the decree shelf) |
| `sentence_type` (head / opener / p / closer) — the decree shelf only | the `sentence` structure | `head` rides as `headings` |
| token — `word` | positional attribute | the text (no lemma or morphology in the Korp VNSK) |
| a bulk download | kaino.kotus.fi | not reachable: a Cloudflare challenge on every path |

No grain upstream serves as a document is rejected, so there is no
rejected specimen.

## Files

- `korp/corpus_info.json` — the real `corpus_info` response for
  VNSK_EUROPAEUS + VNSK_WIKMAN, verbatim.
- `korp/query_wikman_0-1.json`, `korp/query_wikman_2-3.json`,
  `korp/query_europaeus_0-1.json` — real `query` responses (cqp
  `<sentence> []`, `default_context` "1 sentence", the adapter's struct
  list, two sentences each), verbatim. The fetch tests RESTATE the totals
  (21 / 114 recorded) to the four / two sentences served.
- `texts/<CORPUS>/<stem>.jsonl` — six texts in the KorpFetch landing shape
  (structs verbatim, tokens `[word]`), built from real kwic rows recorded
  the same day:
  - `VNSK_WIKMAN/jaahyvaisia1840_rdf.jsonl` — Wikman's farewell poem of
    1840, all 21 sentences.
  - `VNSK_ASETUS/1882,_vp,_lopetuskasky_rdf.jsonl` — the decree closing
    the Diet of 1882, all 7 sentences (no `sentence_n`; `sentence_type`
    head / opener / p / closer; a source name with commas).
  - `VNSK_AHLMAN_SANASTOT/lexik1865_rdf.jsonl` — the first 30 of 206,078
    sentences of Ahlman's Svenskt-Finskt Lexikon (1865); one code
    (`Lexik1865`) over the whole text.
  - `VNSK_KIVI/akk1kev_rdf.jsonl` — the first 30 of 267 sentences of
    Kivi's "Koto ja kahleet" — no `text_datefrom`, title "(1800-luku)".
  - `VNSK_MUUT/aejmelaeus_yhthist1847_rdf.jsonl` — the first 30 of 1,869
    sentences of Æjmelæus's translated history (1847), title head
    "K. Æjmelæus (suom.)".
  - `VNSK_LONNROT/kantele1_1829_rdf.jsonl` — sentences 190–215 of 462 of
    Lönnrot's Kantele 1 (1829): poem codes 23–26 with the editor's
    footnote codes 23a / 24a / 25a interrupting them.
