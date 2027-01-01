# tartu-livonian fixtures

Six texts of **morf_liv_korpus.zip**, the annotated-text file of the
University of Tartu Livonian corpus (Miina Norvik, Tuuli Tuisk, *Tartu
Ülikooli liivi keele korpus*, 2024; DataDOI doi:10.23673/RE-473,
version 1):

https://datadoi.ee/api/access/datafile/7822

Retrieved 2026-12-31. Zip 1,673,151 bytes, md5
58f54ab3b5fe940d348e095c9d664089 (the dataset record's own checksum),
sha256 c2807fce8fea61932bb3b84ff48aa67ed43cf360d576f24a66de4e23257afed2.

Licence: the dataset record's licence, "CC BY 4.0"
(http://creativecommons.org/licenses/by/4.0). These excerpts are
redistributed under it. Cite: Norvik, Miina, Tuuli Tuisk. 2024. Tartu
Ülikooli liivi keele korpus. Tartu Ülikooli eesti ja üldkeeleteaduse
instituut. https://doi.org/10.23673/re-473.

## Delivery grains

The dataset serves nine files: `README.txt`, `liivi_korpuse_taustaks.txt`
(annotation notes), `metaandmed_kirjalikud.csv` (the written texts'
speaker metadata), four frequency lists `sagedusloend_*.csv`,
`migratsioonieelne_statistika.html` and `morf_liv_korpus.zip`. The
adapter fetches the zip only; the other eight files are never requested
(the CSV repeats each text's own `<info>`, the lists and the statistics
page are derived from the texts), so no specimen of them sits here.

Inside the zip: `liivike/kirjalikud/<collection>/…/<stem>.xml` (198
written texts) and `liivike/suulised/<stem>.xml` (3 recordings) — 201
XML files and 8 directory entries. ZipFetch unpacks the single top
directory `liivike/`, so the tree here starts at `kirjalikud/` and
`suulised/`. Document = text file, passage = `<lause>`, tokens =
`<sone>`; no grain is rejected.

## The trim

Each file is cut at a `<lause>` boundary with `</sisu></liivike>` kept;
every kept byte is upstream's (CRLF line ends included):

- `kirjalikud/Kettunen_1925/Kettunen_01.xml` — first 3 of 23 sentences
  (East Livonian, Irē, recorded 1925; a fully glossed word with lemma,
  Estonian and English meaning, part of speech and form).
- `kirjalikud/Kettunen_1925/Kettunen_45.xml` — first 5 of 12 (West
  Livonian, Lūž, 1920): the phonograph line "(Phonogr. nr. 2)", the
  speaker-and-date line, and l4 — upstream's blank sentence, one
  `<sone>` holding a single space.
- `kirjalikud/Magiste_1964/Magiste_01.xml` — whole (3 sentences; 1943):
  the Finnish speaker line and title (numbers, comments and an
  other-language word only), then a long sentence with "[sic]".
- `kirjalikud/Setala_1953/Tarinoita/Tarinoita_02.xml` — whole (6
  sentences; Salaca Livonian, Īra, "1888?"; the title token styled
  `pealkiri`, page "?").
- `kirjalikud/Setala_1953/Tarinoita/Tarinoita_19.xml` — first 2 of 19
  (West Livonian, Pizā).
- `suulised/SU0271-07_LIIVI_Grizelda_Kristin.xml` — first 3 of 76 (the
  2010 recording at Vaid: three interviewers, the recording and
  transcription record; an interviewer's line).
