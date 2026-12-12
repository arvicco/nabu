# Zhang, Jacques & Lai 2019 Gyalrong–Old Chinese cognates (lexibank/zhangrgyalrong) — fixture

Retrieved 2026-11-23 from github.com/lexibank/zhangrgyalrong at commit `51cdc51964a9a3c0d194f01b6d1ab89c56db2613` (the default-branch head; the repository has never tagged a release and has no Zenodo record). Every fixture file below is a byte-verbatim excerpt of the raw file at that commit (records kept whole, record SET trimmed).

## Delivery grains

cldf/ (ACCEPTED — forms, languages, parameters, cognates; no cognatesets table). The repository's other paths (raw/ — the paper's tsv tables and concept mappings; etc/; the build script) lie outside the sparse fetch cone (cldf, LICENSE, README.md) and never reach the tree.

## Kept cognate sets

- `1` — 'the axe' (斧) — Middle Chinese pjuX, Old Chinese *praʔ, Cogtse/Brag-bar Situ, Japhug
- `14` — 'the bovine' (牛) — the dataset's only Zbu form
- `22` — 'to protect' (保) — Values with an inner space (Brag-bar "u-pû ka-viɛ̂", Japhug "ɯ-pɯ kɤ-pa")

## Recipe

For the kept set ids: cognates.csv rows with those Cognateset_IDs; forms.csv rows those judgments name; languages.csv / parameters.csv rows those forms name. Rows keep upstream's file order and raw bytes (every record is a single line upstream).

## Upstream count reconciliation

README: 7 varieties, 120 concepts, 603 lexemes; "603 cognates in 122 cognate sets (0 singletons)". Full-scale dry parse (2026-11-23): 122 entries, 603 reflex rows (297 display-only — the four Gyalrongic varieties carry no ISO code; 0 loans, 0 doubts); no unjudged forms. accepted 122 = upstream's 122.

## License

CC BY-NC 4.0 — README "This dataset is licensed under a https://creativecommons.org/licenses/by-nc/4.0/ license", the LICENSE file (Attribution-NonCommercial 4.0 International legal code), cldf-metadata.json `dc:license` and metadata.json agree. No ND clause.

## The v1.0 re-pin (2026-12-12)

Upstream released v1.0 on 2026-11-25: GitHub tag `v1.0` (commit `b5b8dece`)
archived as Zenodo record 24530863 (DOI 10.5281/zenodo.24530863,
cc-by-nc-4.0; `lexibank/zhangrgyalrong-v1.0.zip`, 85,355 bytes, md5
`f98cf0a5d5dd664c4b90ab7c39813ef1` verified against the record, sha256
`014ab487f5bd52e6cdd93b12f75a98522c0b211443b3022da2b8e6f5c888178d`). The
adapter now fetches that zip. Between commit `51cdc519` and the tag, the
CLDF's forms, languages and cognates tables are byte-identical;
parameters.csv grows from 120 to 308 concepts (the extra ones are named by
no form), and the full dry parse reads the same 122 entries with every
content hash unchanged. Every fixture record above is present verbatim in
v1.0. The release zip also carries raw/ (the paper's tables and concept
mappings) — a rejected grain, skipped by rule — and etc/ and the build
script (machinery).
