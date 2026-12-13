# digilibLT CapiTainS TEI fixtures

Real upstream samples from the Lasciva Roma CapiTainS conversion of the
digilibLT library (Biblioteca digitale di testi latini tardoantichi,
Università del Piemonte Orientale), trimmed but structurally intact
(CLAUDE.md fixture rules).

- **Retrieved:** 2026-12-13 — a clone of
  <https://github.com/lascivaroma/digiliblt> at commit
  `8132d7040531e18cd3135a23d964cff0be302e89` (2026-12-09, HEAD on
  2026-12-13).
- **License:** the repository's `LICENSE.md`, whose heading (kept here as
  the trimmed `LICENSE.md`) reads "Creative Commons
  Attribution-NonCommercial-ShareAlike 4.0 International", followed by the
  full legal code. The per-file headers (kept) point at the digilibLT
  site's licence, `creativecommons.org/licenses/by-nc-sa/3.0/it/`.
  Upstream README: "This version of the DigilibLT corpus makes use of the
  Capitains definition of passages and structures, in order to make
  passages machine-actionable". Credit digilibLT and the conversion.
- **Layout:** mirrors upstream: `data/<textgroup>/__cts__.xml`,
  `data/<textgroup>/<work>/__cts__.xml`, and the edition
  `data/<textgroup>/<work>/<textgroup>.<work>.digilibLT-lat1.xml`.
- **Trim rule:** the teiHeader is kept whole (the trimmed files are
  re-serialized, so an empty element's `" />"` reads `"/>"`; no other
  byte of the header differs); inside the body only the first citation
  units are kept and closing tags restored. Small files are whole
  (`manifest.yml` records which).

## Delivery grains (upstream serves)

| Grain | Upstream count (commit 8132d70) | Adapter |
|---|---|---|
| edition file `data/<tg>/<work>/<urn>.xml` whose digilibLT id is declared in `DigilibltTei::ACCEPTED` | 19 (the 18 texts the lemmatized lane lacks + the clean dlt000079) | **the document** |
| edition file of a text the lemmatized `digiliblt` lane holds | 376 | skipped by rule, counted ("held in the lemmatized lane") |
| `__cts__.xml` textgroup / work catalog files | 630 | catalog — read for the author groupname and work title, never a document |
| `sources/dltNNNNNN.xml` (the original digilibLT TEI the conversion started from) | 387 | outside the sparse cone, never fetched |
| root `digiliblt.xml`, `corpus.json`, `urns.csv`, `sources.csv`, `authors.tsv`, `xpaths.csv`, XSL and Python tooling | — | outside the cone (`urns.csv` is stale for 5 editions — not read) |

The dedup key is the digilibLT id in each header's
`publicationStmt/idno`. Three upstream editions carry a wrong idno
(the adapter's `IDNO_CORRECTIONS`); `phi1363.phi002` here is one of them
(idno DLT000024; the text is σχήματα λόγου, digilibLT dlt000570).

## Files

| Fixture | digilibLT id | Role |
|---|---|---|
| `data/dlt000571/dlt000571/…` | dlt000571 | accepted — Itinerarium Antonini Placentini, recensio prior; chapters cited `1S`/`1R` (Sangallensis and Rhenaugiensis texts) by `div/@n` |
| `data/tlg4096/tlg004/…` | dlt000589 | accepted — Hermeneumata Bruxellensia; `div/@n` > `.//dap:self-closing(milestone[@unit='page'])/@n`, delim `:` |
| `data/stoa0217a/stoa001/…` | dlt000387 | accepted — Pacatus, panegyric to Theodosius (Rome, 389); `div/div/@n`; no creation date, the title names the year |
| `data/stoa0077a/stoa001/…` | dlt000079 | accepted — Cassius Felix, De medicina: the clean copy of the text whose CoNLL-U is damaged in the lemmatized lane |
| `data/dlt000441/dlt001/…` (whole) | dlt000441 | accepted — Ps.-Scaurus, De ordinatione partium orationis: the whole text inside one editorial `<del>` |
| `data/dlt000013/dlt001/…` | dlt000013 | REJECTED specimen — Anthimus, held in the lemmatized lane: skipped by rule |
| `data/phi1363/phi002/…` (whole) | dlt000570 (idno says dlt000024) | REJECTED specimen — held; the idno correction keeps the skip census true |
| `LICENSE.md` | — | the licence heading |
