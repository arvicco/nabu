# NorthPeruLex (lexibank/northperulex) — fixture

Retrieved 2026-12-23 from GitHub's commit-addressed archive of
github.com/lexibank/northperulex at commit `a7e45586bb8195ef30958eb2c39c80cffecd0243`
(tag v1.1, 2026-06-22; the repository carries a .zenodo.json, but no Zenodo record
was reachable at intake):
https://codeload.github.com/lexibank/northperulex/zip/a7e45586bb8195ef30958eb2c39c80cffecd0243 —
1,004,629 B, sha256 `e3d61805b68f52138cb10af1c60a62d3ec736b48652de3f189974ed1cd987054`
(two downloads byte-identical; the adapter's hard pin). Every fixture file is a
byte-verbatim excerpt of that tree (records kept whole, record set trimmed).

License: README "This dataset is licensed under a CC-BY-4.0 license"; LICENSE is
the CC BY 4.0 legal code ("Attribution 4.0 International").

## Delivery grains (everything the archive serves)

- `cldf/` — ACCEPTED: forms, languages, parameters, cognates (+ metadata, sources.bib).
  No cognatesets.csv; languages.csv has no Is_Proto column. One document.
- `raw/` — REJECTED: the source table `raw.tsv` (553 KB), `sources.bib`, `README.md`,
  `archive/`. Specimen: `raw/README.md`, whole.
- `analysis/` — REJECTED: the sound-correspondence study (Makefile, preprocessing and
  realignment scripts, npl_data/msaligned/patterns tables). Specimen: `analysis/Makefile`, whole.
- `edictor-remote/` — an empty directory in the archive (a submodule pointer); not a grain.
- `etc/`, `lexibank_northperulex.py`, `setup.*`, `test.py`, `.github/` — build machinery;
  `README.md`, `CONTRIBUTORS.md`, `FORMS.md`, `NOTES.md`, `TRANSCRIPTION.md`,
  `.zenodo.json`, `metadata.json` — provenance.

## Kept cognate sets

- `866` — 'name': Proto-Bora-Muinane *momo* heads Bora, Muinane and Ocaina (Huitotoan).
- `2928` — 'water': the Chicham *yumi* set (Aguaruna, Achuar, Huambisa, Shuar).
- `2945` — 'water': Urarina *aʰkaɨ́*, an isolate's single-member set.

Recipe: cognates.csv rows of those sets; forms.csv rows they name;
languages.csv / parameters.csv rows those forms name.

## Upstream count reconciliation

README: 35 varieties, 200 concepts, 4,986 lexemes, 4,986 cognates in 3,660 sets.
Full dry parse at the pin: 3,660 entries, 4,833 reflex rows; 153 of the 156
Proto-Bora-Muinane forms head their sets (4,833 + 153 = 4,986); no form unjudged.
