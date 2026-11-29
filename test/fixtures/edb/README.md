# EDB fixtures

Six WHOLE real records (byte-for-byte uncut) plus the zip's one rejected
member, extracted from the Epigraphic Database Bari's Zenodo EpiDoc data
release:

- Record: <https://zenodo.org/records/3575485> — "EDB. Epigraphic
  Database Bari - Inscriptions by Christians in Rome (3rd-8th cent. CE)
  EpiDoc files", published 2019-12-14, creators Carlo Carletti, Antonio
  Enrico Felle, Anita Rocco; concept DOI 10.5281/zenodo.3575484.
- Artifact: `EDB.zip`, 73,795,003 B, md5
  `0f2144b9838f7c60b7ee3588531ed9d0` (Zenodo-published; verified on
  download), sha256
  `4a3d7536510bb648b79fbb0171c9a581273184e1a1f93e7cf9b293492e745aa4`
  (the adapter's `RELEASE_SHA256` pin).
- Retrieved: 2026-11-29 via
  `https://zenodo.org/api/records/3575485/files/EDB.zip/content`.

## Licence (verbatim)

Every one of the 40,760 records carries the same statement:

    <licence target="http://creativecommons.org/licenses/by-nc-sa/3.0/">This file is licensed under the Creative Commons Attribution-NonCommercial-ShareAlike 3.0 Unported license.</licence>

The Zenodo record's licence field says `cc-by-4.0` and the edb.uniba.it
site footer says CC BY-SA 4.0. The in-file statement governs
(`license_class: nc`). Non-commercial share-alike terms permit this
non-commercial redistribution with attribution, so the samples live in
the public `test/fixtures/` tree like the other NC sources'
(ottoman-ocr, bhsa); `local/fixtures/` is reserved for samples that may
not be redistributed at all.

## Delivery grains (every member of the zip)

| member | count | fate |
| --- | --- | --- |
| `EDB/` | 1 | the one top directory |
| `EDB/EDB<n>.xml` | 40,760 | EpiDoc records — THE document grain (one per inscription) |
| `__MACOSX/._EDB` | 1 | AppleDouble Finder metadata (220 B, binary) — skipped by rule, counted in `discovery_skips` |

Census at retrieval (whole zip): 40,760 well-formed XML files, ids 1–42024
(gaps = EDB numbers absent from the export), localID = filename on all,
202 MB unpacked, all files under 10 KB, UTF-8 without BOM; 691 editions
not NFC (decomposed Greek accents); 8 decoration labels double-encoded
upstream ("Monogr. á¼¸Î·…"). Edition `xml:lang`: la 36,789 · grc 3,445 ·
"la, grc" 526. Dated (origDate notBefore/notAfter-custom) 27,934.

Layout mirrors the workdir (`EDB/` and `__MACOSX/` at the fixture root),
so `discover` scans this directory as-is.

| file | why this one |
| --- | --- |
| `EDB/EDB10079.xml` | The Latin exemplar: a consular-dated deposition (384), expansions, `lb break="no"` splitting words across lines, findspot locus "Coem. Praetextati" in the title, TM idno. |
| `EDB/EDB10699.xml` | A Greek edition (`xml:lang="grc"`) with a `<g type="descriptive">avis cum palma</g>` symbol description and a present repository. |
| `EDB/EDB12677.xml` | The awkward one: the bilingual tag `xml:lang="la, grc"` on Latin written in Greek letters ("Στερκορι ιν πακε"), and a title naming no locus. |
| `EDB/EDB28716.xml` | Three `div type="textpart"` verse stanzas (Pope Pelagius II at San Lorenzo, mosaic, Metrical), five bibliography entries, decoration. |
| `EDB/EDB2617.xml` | A lacuna-only edition (three gaps, no letters) → the whole-inscription `:text` fallback. |
| `EDB/EDB36102.xml` | Filled dimensions, a handNote letter style + letter height, a repository, and upstream's unbalanced "((ancora" converter residue. |
| `__MACOSX/._EDB` | The rejected grain: the archiver's AppleDouble member, pinned so the skip-by-rule is tested. Not listed in `manifest.yml` — the manifest guard's file walk does not see dotfiles. |

A raw GET of the recorded url returns the 74 MB ZIP, not the member
file, so all entries are `whole: false` — fetched for URL-liveness
only, never byte-compared. Re-extract the members from `EDB.zip` after
any refresh.
