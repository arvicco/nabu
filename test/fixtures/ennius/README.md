# ennius fixtures

Retrieved 2026-12-13 from github.com/CIRCSE/QuintusEnniusOperaOmnia,
master at commit 1ad7f23be861a5b29807fe6fbf8e8fcd202368cd (last pushed
2026-07-02), raw URLs
`https://raw.githubusercontent.com/CIRCSE/QuintusEnniusOperaOmnia/1ad7f23be861a5b29807fe6fbf8e8fcd202368cd/<path>`.

## Delivery grains upstream serves

| Grain | Upstream | Taken? |
|---|---|---|
| `conllu_documents/*.conllu` — one LiLa-linked CoNLL-U file per subcorpus (Annales, Tragoediarum_Fragmenta, Comoediarum_Fragmenta, E_fabulis_incerti_nominis, Satura, Varia) | 6 files, 1,289,269 B | **the document grain** |
| the fragment (MISC `CitationHierarchy=<work>, Fr. NNN, V. NN`) inside a file | 750 fragments | **the passage grain** |
| the sentence block inside a fragment | 886 blocks | folded into its fragment (a fragment holds 1–5 blocks; none spans two fragments) |
| `ttl/*.ttl` — the same texts as LiLa RDF (one per subcorpus + `Ennius_corpus.ttl`, the corpus record) | 7 files, ~9.5 MB | rejected: outside the sparse cone; skipped by rule when present (specimen: `ttl/Ennius_corpus.ttl`) |
| `README.md` | the licence and the subcorpus counts | fetched (in the cone), not a document |

## Files

| File | Upstream | Fixture |
|---|---|---|
| `conllu_documents/Annales.conllu` | 564,689 B, 459 blocks, 434 fragments | the header block + every block of the first 29 fragments (Fr. 001–032; 005, 007, 011 are excluded upstream), 33 blocks — Fr. 032 (Ilia's dream) is five sentences over seventeen verses |
| `conllu_documents/Comoediarum_Fragmenta.conllu` | 5,032 B, 5 blocks, 4 fragments | whole (Fr. 648 is two sentences; Fr. 650 carries the multiword range lacrimansque) |
| `conllu_documents/Satura.conllu` | 75,995 B, 44 blocks, 18 fragments | the header block + Fr. 700–702, 3 blocks — the citation names no work ("Fr. 700, V. 01") |
| `ttl/Ennius_corpus.ttl` | 974 B | whole — the rejected grain's specimen |

Trims keep whole sentence blocks and whole fragments, verbatim; the blank
lines between blocks are single (upstream doubles the one after the
header).

## The dialect

The digilibLT header (`# docId=`, `# docTitle=`, `# contributor=`,
`# corpusRef=`, `# docAuthor=` a LiLa author IRI, `# description=`), then
sentence blocks with NO `# sent_id` and NO `# text`; 11 columns per token
line (the ten CoNLL-U columns + the LiLa lemma IRI, `_` when unlinked).
HEAD/DEPREL are `_` throughout (lemma, UPOS and features only). MISC
carries `CitationHierarchy` on every token, `SpaceAfter=No`,
`TraditionalMood`/`TraditionalTense`, and `Tmesis` (6 tokens). The
edition's brackets ride in FORM: `<facit iniuriam>`, `P[h]ilosop[h]ari`.

## Counts (upstream README vs files)

README: Annales 442 fragments / 4,166 tokens; Tragoediarum Fragmenta
204 / 2,860; Comoediarum Fragmenta 4 / 35; E fabulis incerti nominis
49 / 398; Satura 19 / 677; Varia 45 / 1,340 — 763 / 9,476. It names 13
excluded fragments (005, 007, 011, 178, 236, 237, 257, 281, 505, 506, 709,
719, 750). The files: 750 fragments (763 − 13), 9,476 token lines incl.
211 multiword ranges, 9,265 words.

## Licence

README, verbatim: "This resource is licensed under a Creative Commons
Attribution-NonCommercial-ShareAlike 4.0 International License"
(creativecommons.org/licenses/by-nc-sa/4.0/); `ttl/Ennius_corpus.ttl`
names the licence as Wikidata Q42553662 (CC BY-NC-SA 4.0). No LICENSE
file. → class nc.
