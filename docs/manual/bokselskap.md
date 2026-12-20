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

## What the archive lacks

36 of the site's 484 editions: Magnus Lagabøte's laws (the town law,
the hird law, the church law), Missale and Breviarium Nidrosiense, the
fifth ballad volume and *30 ballader*, the National Library's archive
catalogues and music bibliographies, Camilla Collett's letters 1864–68,
Ibsen's *To dikt*, Anna Munch's *Kvinder* and *Skyggernes dal*,
Obstfelder's manuscript poems, Sigbjørn Skåden's *Skuovvadeddjiid
gonagas* and Johan Turi's *Muitalus sámiid birra* — and Amundsen's
airship diary, held from the site's page zip.

## Refresh

A fuller archive drops the same way: new files join
`config/bokselskap_files.yml` (file → the site's edition slug, each
match read by hand), a member the table does not name is counted as
unrecognized and mints nothing. The sha pin makes an identical re-drop
a no-op, and the replaced archive moves to the attic.
