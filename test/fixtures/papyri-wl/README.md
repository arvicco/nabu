# papyri-wl fixtures

Real upstream files of the Papyri-Wörterlisten (compiled by Dieter
Hagedorn and Klaus Maresch, Universität zu Köln), 28th version (dated
11.12.2025 by its compilers, converted 2026-11-20), from
https://github.com/cceh/papyri-wl-data (branch master, commit
edba80c57b5b20d0ef19fa5a0dc2055e663abcd9, release v28 of 2026-11-23).

Retrieved 2026-12-25 from
`https://raw.githubusercontent.com/cceh/papyri-wl-data/master/<path>`.
The subdirectory `papyri-wl-data/` mirrors the clone's layout (the
repository's own README.md sits at its root, so the clone is one level
down here); the tests use it as the source's workdir.

## What upstream serves (every grain)

| upstream path | grain | taken? |
|---|---|---|
| `current/<grc\|la>/<category>/wl-<lang>-NNNNN.xml` (38,606 files; categories general, persons, geography, monthsDays, religion) | one TEI file per entry (`<entry xml:id>`) | TAKEN — the entry is the grain; one dictionary document per language × category directory; shelves `papyri-wl` (grc) and `papyri-wl-lat` (lat) |
| `current/corpus.xml` | the aggregate teiCorpus: the header (with the bibliography of the indexed volumes) and an `<xi:include>` of every entry file | rejected as a document by rule; READ as the entry list |
| `README.md` | upstream's generated README, with the advertised count | rejected by rule; read for the count |
| `LICENSE` | the CC BY 4.0 legal code | rejected by rule |
| `meta/` (about, editors, literature, versions), `staging/` (the XProc conversion from FileMaker exports), `validation/` (ODD, RNG) | apparatus and workflow | outside the sparse fetch cone, never fetched |

Upstream's count (README): "Die Wörterlisten umfassen 38606 Einträge,
wovon 36216 in griechischer und 2390 in lateinischer Sprache (Stand 20.
November 2026, 28. Fassung)". A dry parse of the full data on 2026-12-25
loaded 38,606 entries (36,216 grc, 2,390 lat), 0 errored.

## The cut

- Entry files, whole (21): Greek general `wl-grc-00001` (ἄβα), `00010`
  (ἀββᾶ, volume notes "Index 4" and "II"), `00018` (αβλανα[, an
  incompletely preserved word), `00047` (ἀγγαρεία) and `00050` (ἀγγαρία,
  pointing at each other), `00652` (ἄν 2, a homograph, "= ἐάν") and
  `03177` (ἐάν, 173 volumes), `00959` (ἀννωνάριος → Latin annonarius),
  `11842` (τροῦλλα → Latin trulla), `35712` (σκοπελ( ), an abbreviation,
  added in the 28th version); Greek geography `13003` (α ς τοπαρχία),
  monthsDays `16741` (Ἀγριάνιος), persons `21565` (Κοοϩα, a Coptic
  letter in a Greek name) and `29313` (]ασζητ), religion `29333` (ἀββᾶ
  Ἱέρακος κοινόβιον); Latin general `wl-la-00767` (annonarius) and
  `01953` (trulla), geography `00616` (Aegyptia dioecesis), monthsDays
  `00002` (Aprilis, two pointers to entries not in the fixture), persons
  `00023` (Aberus), religion `00672` (Concordia).
- `current/corpus.xml`, trimmed: upstream lines verbatim — the
  teiCorpus opener, titleStmt and edition, the publicationStmt with the
  licence, the closing header tags, then the 21 `<xi:include>` lines of
  the files above in upstream order, then `</teiCorpus>`. The
  bibliography, the respStmts of contributors, the revision history and
  the about text are cut. No text was edited.
- `README.md` and `LICENSE`, whole: the rejected grains.

## Licence

CC BY 4.0: every file's teiHeader `<licence
target="https://creativecommons.org/licenses/by/4.0/">`: "Dieses Dokument
wurde unter der Creative Commons Attribution 4.0 Unported-Lizenz (CC BY
4.0) veröffentlicht." Credit: Papyri-Wörterlisten, D. Hagedorn and K.
Maresch, Universität zu Köln.
