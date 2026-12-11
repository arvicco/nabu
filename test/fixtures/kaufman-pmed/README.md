# PMED — A Preliminary Mayan Etymological Dictionary (lexibank/kaufmanpmed) — fixture

Retrieved 2026-12-11 from GitHub's commit-addressed archive of github.com/lexibank/kaufmanpmed at commit `c29bbfb1bcd1f7d211cc72047e9dcb32e86db930` (main, 2026-11-25; the repository has never tagged a release and has no Zenodo record): https://codeload.github.com/lexibank/kaufmanpmed/zip/c29bbfb1bcd1f7d211cc72047e9dcb32e86db930 — 1,797,714 B, sha256 `71c3808a6b90749dbc8efac50165bd4256f310293a69b51bfc6924d817918073` (two downloads byte-identical; the adapter's hard pin). The zip unpacks under `kaufmanpmed-c29bbfb1bcd1f7d211cc72047e9dcb32e86db930/`; every fixture file below is a byte-verbatim excerpt of that tree (records kept whole, record SET trimmed). The archive applies upstream's `cldf/.gitattributes` (`*.csv text eol=crlf`), so the CSVs carry CRLF line ends.

## Delivery grains (everything the archive serves)

- `cldf/` — ACCEPTED: the CLDF Wordlist (forms, languages, parameters, cognates, cognatesets + cldf-metadata.json), one document.
- `raw/` — REJECTED: `pmed.txt`, the plaintext of the 2003 dictionary the lexibank script parses (4.4 MB), and `sources.bib`. Specimen `raw/pmed.txt`: lines 1–11 (the title page) and 5674–5684 (the pM *xiib' etymology that set 153 derives from).
- `etc/` (concepts, languages, orthography profile), `lib/` and `lexibank_kaufmanpmed.py` — build machinery; `README.md`, `CONTRIBUTORS.md` — provenance. Not grains.

## Kept cognate sets

- `4` — 'to fight' — a proto-Mayan reconstruction (*ty'a7, Form_ID) with NO judged member: one of the 44 listed sets that mint nothing, counted
- `153` — 'male' — proto-Mayan *xiib' heads seven members, Epigraphic Mayan and proto-Ch'olan among them; semantic field KINSHIP & SOCIAL ORGANIZATION
- `426` — head, cabeza — a reconstruction at the Huehuetenango + proto Eastern Mayan level (*jool.oom, variety HuepEM, no Name), a set comment, a nameless proto member (pPOQ), two judgments upstream lists twice; Description `None`
- `2064` — milpa — *7alVj at the pWM + pWa level (variety pWMpWa, no Name); Description and head concept both `None` (pylexibank's null), so the first member's concept glosses the set

## Recipe

For the kept set ids: cognatesets.csv rows with those IDs; cognates.csv rows with those Cognateset_IDs; forms.csv rows those judgments (and the cognatesets' Form_ID heads) name; languages.csv / parameters.csv rows those forms name. Rows keep upstream's file order and raw bytes (the CSV reader's own line text).

## Upstream count reconciliation

README: 129 varieties (47 Glottocodes), 5,932 concepts, 40,424 lexemes, 37,812 cognates in 3,034 cognate sets. cognatesets.csv lists 3,078 sets. Full-scale dry parse at the pin: 3,034 entries (2,906 headed by a reconstruction, 128 by their concept), 37,810 reflex rows; 44 listed sets carry no judgment and mint nothing — skipped by rule, counted; 637 forms sit in no set and mint nothing, counted. accepted 3,034 + skipped 44 = upstream's 3,078.

## License

CC BY 4.0 — README "This dataset is licensed under a CC-BY-4.0 license". The repository ships no LICENSE file; the README statement is taken as the grant.
