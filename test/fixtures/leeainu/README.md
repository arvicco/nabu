# Lee & Hasegawa 2013 Ainu dialect cognate sets (lexibank/leeainu) — fixture

Retrieved 2026-12-23 from GitHub's commit-addressed archive of
github.com/lexibank/leeainu at commit `6f11257c804e0cb412696c141000b82324d3b6a2`
(tag v1.2, 2025-01-05; no Zenodo record reachable at intake):
https://codeload.github.com/lexibank/leeainu/zip/6f11257c804e0cb412696c141000b82324d3b6a2 —
233,446 B, sha256 `e889b45fbeb8f32d9d4cbbb1ed85774129147578ce3aa2fb77ed1b63b4c1ede4`
(two downloads byte-identical; the adapter's hard pin). Every fixture file is a
byte-verbatim excerpt of that tree (records kept whole, record set trimmed; the
CSVs keep their CRLF line ends).

License: README "This dataset is licensed under a CC-BY-4.0 license"; LICENSE is
the CC BY 4.0 legal code ("Attribution 4.0 International").

## Delivery grains (everything the archive serves)

- `cldf/` — ACCEPTED: forms, languages, parameters, cognates (+ metadata, sources.bib).
  No cognatesets.csv. One document.
- `raw/` — REJECTED: Hattori and Chiri's dialect spreadsheet (`AinuHattoriChiri.xlsx`
  and its CSV export), `sources.bib`, `README.md`. Specimen: `raw/README.md`, whole.
- `etc/`, `lexibank_leeainu.py`, `cogsets.py`, `setup.*`, `test.py` — build machinery;
  `README.md`, `CONTRIBUTORS.md`, `FORMS.md`, `TRANSCRIPTION.md` — provenance.

## Kept cognate sets

- `i-1` — 'I': 15 dialects, three of them Sakhalin.
- `fire-1` — 'fire': the Hokkaido *ape* set (13 members, no Sakhalin row).
- `fire-2` — 'fire': the *unci* set — Sôya (Hokkaido) and all six Sakhalin dialects.
- plus form `yakumo-3_we-1` ('we'), judged in no set: counted, mints nothing.

Recipe: cognates.csv rows of those sets; forms.csv rows they name plus the extra
form; languages.csv / parameters.csv rows those forms name.

## Upstream count reconciliation

README: 19 varieties, 199 concepts, 3,980 lexemes, 3,769 cognates in 349 sets.
Full dry parse at the pin: 349 entries, 3,769 reflex rows (2,564 ain, 1,205 ain-sak);
211 forms sit in no set and mint nothing (3,769 + 211 = 3,980).
