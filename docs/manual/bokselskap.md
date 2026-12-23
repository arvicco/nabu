# Bokselskap — taking the publisher's TEI archive (manual drop)

Where from: the publisher's own archive of the editions' TEI files (bokselskap.no, Det norske språk- og litteraturselskap), given by email for private research use — the site itself (https://www.bokselskap.no) serves no XML.

*Bokselskap* (bokselskap.no) is the digital library of Det norske språk-
og litteraturselskap, run with the National Library of Norway: about
480 editions of Norwegian literature from the Middle Ages to the 20th
century. The site serves each edition as reading pages and as EPUB,
MOBI, PDF and an html zip; the TEI P5 files those are made from are not
published. The publisher gives them for private research use: one zip
of the TEI files, sent by email on 2026-12-15 (the use itself granted by
email, 2026-12-09). The terms: the files in a private research library,
the editions credited beside every passage, nothing republished — so the
archive and any sample of it stay out of every public surface.

## The drop, step by step

1. Take the archive of TEI files the publisher sent (one zip, the files
   flat inside: BS_Bjornson_Arne_tekst.xml …). The archive of 2026-12-15:
   51,725,725 bytes, 457 files (about 160 MB unpacked), sha256
   `3b09bbacb8078c6041bad135fd22ee1a877a96bdbacdc466f50e623cf8ded047`.
2. Copy it, unopened, under the name bokselskap-xml.zip
3. Place it at `incoming/bokselskap/bokselskap-xml.zip` in the library
   root.
4. Run `bin/nabu sync bokselskap`. The drop is validated (zip magic
   bytes and at least one member that `config/bokselskap_files.yml`
   names), moved into `canonical/bokselskap/`, and sha-stamped in
   `.manual-fetch.json`. The parse reads the zip in place: the file
   table links 453 files to 448 of the site's editions and skips four by
   rule (an editors' commentary volume, three earlier transcriptions a
   newer edition supersedes); with the one edition still read from a
   page zip held from the site (Amundsen's airship diary), 449
   documents.

The two census pages under `canonical/bokselskap/catalog/` (the
catalogue and the download page, taken from the site on 2026-12-10)
stay where they are: they give each edition its year, genre, period,
publisher and series. Nothing is fetched from the site.

## The second archive (2026-12-22)

The publisher sent a second zip on 2026-12-22 with editions the first
lacked: `XMLBokselskapTilArVicco_Add20261222.zip`, 2,367,014 bytes,
11 files (9,830,846 bytes unpacked), sha256
`c998b344238bcb4658c7a38a255c7722d8338e82a439803838f8e4c499f3198f`.

1. Copy the second archive (2026-12-22, the editions the first lacked),
   unopened, under the name bokselskap-xml-2.zip
2. Place it at `incoming/bokselskap/bokselskap-xml-2.zip` in the library
   root, beside nothing else (the first archive is already held).
3. Run `bin/nabu sync bokselskap`. The drop is validated as the first
   was, moved into `canonical/bokselskap/` BESIDE `bokselskap-xml.zip`
   (which stays where it is), and its sha joins the first's in
   `.manual-fetch.json`. The parse reads both archives: each of the
   eleven files is an edition of its own (`config/bokselskap_files.yml`
   names them), none re-sends a file of the first archive, so the source
   grows from 449 to 460 documents (about 46,900 passages more).

Should a later archive carry an edition an earlier one holds, the later
copy is read and the earlier file is counted as skipped by rule.

## What the archives lack

The first archive lacked 36 of the site's 484 editions: fourteen named
editions, 21 titles of the thematic series and Amundsen's airship diary
(below). The second covers eleven of the
fourteen: Magnus
Lagabøte's laws (the town law, the hird law, the church law), Missale and
Breviarium Nidrosiense, the fifth ballad volume, Camilla Collett's
letters 1864–68, Ibsen's *To dikt*, Anna Munch's *Kvinder* and
*Skyggernes dal*, and Obstfelder's manuscript poems.

Not granted (the publisher, by email, 2026-12-22): "Unfortunately I am
not premitted to include neither Skådens Skuovvadeddjiid gonagas, Turis
Muitalus sámiid birra nor 30 ballader." Sigbjørn Skåden's
*Skuovvadeddjiid gonagas*, Johan Turi's *Muitalus sámiid birra* and *30
ballader* are therefore not held and not asked for again.

Still absent, and not asked for: the National Library's thematic series
(NB tema — archive catalogues, music bibliographies and the like, 21
titles), which the publisher left out on purpose. Amundsen's
airship diary is held from the site's page zip.

## Refresh

A fuller archive replacing the first drops the same way: new files join
`config/bokselskap_files.yml` (file → the site's edition slug, each
match read by hand), a member the table does not name is counted as
unrecognized and mints nothing. The sha pin makes an identical re-drop
a no-op, and the replaced archive moves to the attic.
