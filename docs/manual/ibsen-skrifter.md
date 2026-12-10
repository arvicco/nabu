# Henrik Ibsens skrifter — acquiring the main-text archive (manual drop)

Where from: the edition's XML deposit https://doi.org/10.18710/475UNT (DataverseNO, CC BY-NC 4.0; the edition itself is https://www.ibsen.uio.no/).

*Henrik Ibsens skrifter* is the scholarly edition of Ibsen's writings
made at the University of Oslo (Centre for Ibsen Studies): the book
edition in 16 volumes (2005–2010) and the digital edition at
www.ibsen.uio.no. The site shows the texts as pages and offers EPUBs
(www.ibsen.uio.no/ebok.html); it does not link its XML. The XML is
public as one deposit on DataverseNO: "Replication Data for: Henrik
Ibsen's Writings, Version 1.4" (doi:10.18710/475UNT, released
2026-01-05; `HISe_v1-4.zip`, 235.6 MB, MD5
`eade14086adb48b8db372c572d1c3b6d`, beside a `00_README.txt`). That
deposit is the whole digital edition — transcriptions of every
manuscript and print, facsimiles, commentaries, introductions. This
library reads only the edition's **main texts** ("hovedtekst", the
files named `<id>ht.xml`): the text of each play, poem and letter the
edition prints.

Licence: the edition's home page, under "Lisens": "Ibsens tekster: CC
BY-NC 4.0" (the editors' introductions are CC BY-NC-ND 4.0 and are not
read here); every main-text file's header repeats "© cc by-nc 4.0", and
the deposit is CC BY-NC 4.0. Non-commercial use, with credit to
Henrik Ibsens skrifter, Universitetet i Oslo.

## The drop, step by step

1. Get the edition's main-text XML: the play files (Brht.xml, PGht.xml
   …), the four letters files (B1844-1871ht.xml …) and the poems file
   (Diktht.xml). Download
   `HISe_v1-4.zip` from the deposit page (the dataset's "Access
   Dataset" / file download; DataverseNO may ask you to accept the
   licence first) and take the main-text files out of it — the deposit's
   README describes its folders.
2. Pack them as Corpus.zip with the tree Corpus/Drama/,
   Corpus/Letters/, Corpus/Poems/ (an archive received in that shape is
   dropped as received). The set read on
   2026-12-10: 38 play files, 4 letters files (1844–1871, 1871–1879,
   1880–1889, 1890–1905), 1 poems file; 4,359,791 bytes, sha256
   `3c802e969a7d6021e12797e614eb613d4e088df2b457585d51afc784db99582f`.
3. Place it at `incoming/ibsen-skrifter/Corpus.zip` in the library root.
4. Run `bin/nabu sync ibsen-skrifter`. The drop is validated (zip magic
   bytes and at least one `Corpus/<Drama|Letters|Poems>/<id>.xml`
   member), moved into `canonical/ibsen-skrifter/`, and sha-stamped in
   `.manual-fetch.json`. The parse reads the zip in place: 2,728
   documents (38 plays, 2,428 letters, 262 poems) / 97,098 passages;
   macOS furniture in the archive (`__MACOSX/`, `.DS_Store`) skips by
   rule.

Not verified here: the folder layout inside `HISe_v1-4.zip` (the file
was not downloaded when this recipe was written — the deposit's README
is the guide for step 1).

## Refresh

A fresher release drops the same way; the sha pin makes an identical
re-drop a no-op, and the replaced archive moves to the attic.
