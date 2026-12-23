# giellalt-corpus fixtures

Real converted files from the ten GiellaLT corpus repositories the
adapter takes (github.com/giellalt/corpus-<lang>, branch main), retrieved
2026-12-23 from
`https://raw.githubusercontent.com/giellalt/corpus-<lang>/main/converted/<path>`.
Each sits under its repo's directory name, mirroring the canonical layout
`canonical/giellalt-corpus/<repo>/converted/…`. Every file is whole and
unmodified except the trimmed Wikipedia specimen (below).

Upstream HEADs at retrieval: corpus-sme `37cdbf4602d4`, corpus-smn
`869bfd651874`, corpus-sma `5c903707edbd`, corpus-smj `453e73a9a309`,
corpus-sms `8cfd0553d5c0`, corpus-sjd `e9491b5845c1`, corpus-sje
`53821b204a64`, corpus-sju `0769a108d8af`, corpus-fit `7ee280021957`,
corpus-fkv `7f0de43106bd`.

| file | what it pins |
|---|---|
| `corpus-sme/converted/hist/bible/nt/58phmsme1895.sfm.xml` | Philemon from the North Sámi Bible of 1895 (Friis orthography): year, publisher, a `type="title"` paragraph |
| `corpus-sme/converted/hist/ficti/En_kort_Tale_i_Lappernes_Spraag.sme.pdf.xml` | Leem's sermon of 1757, OCR (`conversion_status ocr`), with Danish paragraphs the header declares |
| `corpus-sme/converted/admin/allaskuvla/samas.no/proseavttat_1.html.xml` | a one-word web page (the corpus's many thin admin pages) |
| `corpus-smn/converted/hist_orig/ficti/borg1861.pdf.xml` | Borg's Inari tales of 1861 with Finnish and Swedish paragraphs, both declared |
| `corpus-sjd/converted/facta/saamkill/pippipresentation.txt.xml` | Kildin Sámi in Cyrillic: two authors, year, place, collection — and the language guesser's noise (Mansi, Udmurt, Hill Mari verdicts on Kildin paragraphs) |
| `corpus-sje/converted/ficti/sje18930000a-halasz1893a-22.txt.xml` | a Pite Sámi text from Halász's 1893 collection; no header year |
| `corpus-sju/converted/science/other/nya_vatten_dunkla_speglingar_sju.pdf.xml` | an Ume Sámi abstract: author, translator, year |
| `corpus-smj/converted/hist/news/laakkaamus_samita/lakkamus_samita_3_1906.pdf.xml` | the Lule Sámi Låkkåmus samita, 1906: empty title, no year, guesser verdicts in Romanian, Estonian, Greenlandic |
| `corpus-sma/converted/ficti/44469.html.xml` | a South Sámi tale with declared Swedish paragraphs, `<free/>` availability |
| `corpus-sms/converted/facta/lundui.fi/perinnetalo.pdf.xml` | a Skolt Sámi OCR page of seventeen empty paragraphs and one word |
| `corpus-fkv/converted/bible/nt/johannes_3_16.doc.xml` | John 3:16 in Kven: translator, translated from Norwegian, year |
| `corpus-fit/converted/news/haparandabladet/tyst_protest_mot_bomber_6.5.pdf.xml` | a Meänkieli news item whose origFileName is a local working path |

## Upstream's delivery grains

Each repository serves `converted/` (one XML file per source file — THE
document grain), `analysed/` (the same files through the project's
analyser), and in corpus-sme also `tmx/`, `goldstandard/`,
`correct-no-gs/`, `nodalida2019/` and `stable/`; the fetch's sparse cone
is `/converted/` only, so those never reach canonical/. Inside
`converted/` two grains are rejected by rule, one real specimen of each
pinned here:

| file | grain | rule |
|---|---|---|
| `corpus-fit/converted/wikipedia/fitwiki.txt.xml` | a whole Wikipedia re-wrapped as one file — TRIMMED: the header and the first three paragraphs kept verbatim, closing tags appended (upstream 851,147 bytes) | a Wikipedia dump |
| `corpus-smn/converted/speccorp/wikipedia/hiller.correct.txt.xml` | a spell-checker test text with inline `{error}€{correction}` markup (whole) | a spell-checker test text |

corpus-vep, corpus-olo and corpus-vro serve nothing but such a Wikipedia
dump and are left out of the roster.

License: no licence file in the repositories; GiellaLT's documentation
(giellalt.github.io/ling/corpus_repositories.html) states that the corpus
"is divided in a free part, where texts that we can redistribute are
gathered", and the public repositories are that part — so the samples
ship here publicly. Credit: GiellaLT — Giellatekno (UiT The Arctic
University of Norway) and Divvun (the Norwegian Sámi Parliament), and the
authors and translators named in each file.
