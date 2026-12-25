# langas fixture

REAL answers of LANGAS — Lenguas generales de América del Sur (CNRS),
https://langas.cnrs.fr/ — retrieved 2026-12-25 from its JSON interface,
`https://langas.cnrs.fr/script/langasAPI.php`. Licence: the site's sidebar
badge, "Creative Commons license", linking
https://creativecommons.org/licenses/by-nc-sa/2.0/fr/ — redistributable with
credit, non-commercially, share-alike.

Every answer begins with a PHP deprecation warning in HTML before its JSON
(`{"data":[…]}`); the files keep it byte-verbatim.

## Delivery grains

- The corpus count, `?corpus_count=1` — the four corpora with their record
  counts (guarani 81, quechua 31, tupi 6, aymara 0). A census, never a
  document. Pinned whole: `canonical/map/corpus-count.json`.
- The corpus list, `?corpus=<id>` (1–4) — each corpus's records (id, siglum,
  short title, year, author). A census, never a document. Pinned whole:
  `canonical/map/corpus-1.json` … `corpus-4.json` (corpus 4, Aymara, lists
  nothing). The Quechua list carries upstream's sigla cut by bytes
  (`[q_Ore\xC3_1598_Symb]`): it is not valid UTF-8, and the adapter reads
  the lists' ids at the byte level.
- The record — TAKEN, one document each: `?fiche_document=<id>` (the
  catalogue record), `?fiche_auteur=<id>` (the author record) and
  `?extraits=<id>` (the segments), held together as
  `canonical/docs/<id>/document.json`, `author.json`, `extracts.json`:
  - `43` — Oré, *Symbolo* (Lima 1598), Quechua, transliteration only; its
    catalogue record carries the byte-cut siglum. Segments TRIMMED to the
    first 10 of 396.
  - `50` — O'Higgins, *Hatun Chile llaqtaq apunmi* (1819), Quechua, with
    paleography, transliteration and the modern translation. Segments
    TRIMMED to the first 12.
  - `59` — the Huarochirí manuscript (1608), Quechua, transliteration and
    the modern Spanish translation only. Segments TRIMMED to the first 14
    of 1,496 (the introduction and the opening of chapter 1).
  - `10` — the cabildo of Concepción to Governor Andonaegui (1753),
    Guaraní, with paleography, transliteration and the period Spanish
    version. Segments TRIMMED to the first 12 of 135.
  - `96` — Thevet, *La Cosmographie universelle* (Paris 1575), Tupi prayers;
    segment 1 carries a Windows-1252 quote stored as U+0092. Whole.
  - `103` — the Oxford Tupi manuscript (before 1591), Tupi; segment 1 has no
    Tupi text, only the Portuguese heading. Whole.
  Trimming cut the segment array at element boundaries, byte-level; every
  kept byte is upstream's.
- REJECTED grains:
  - `?extrait=<segment id>` — one segment again, the same fields as in the
    record's segments. Pinned: `api/extrait-1694.json` (segment 1 of 50).
  - An id upstream does not hold answers `{"data":[]}` with HTTP 200 (the
    crawl ledgers it as empty). Pinned: `api/fiche-document-9999.json`.
  - Record 73 (Serrano, *De la diferencia entre lo temporal y lo eterno*,
    Loreto 1705, Guaraní), retrieved 2026-12-25: `api/fiche-document-73.json`,
    `api/fiche-auteur-73.json`, `api/extraits-73.json`, whole. Its segments
    answer `{"data":[]}` (the crawl ledgers it empty), and its catalogue
    record is not JSON: `su_titre_complet` opens on a bare quotation mark,
    `""Alegoría del jaguarete y del mba'e mymba miri", in DE LA …"`. The
    pin for the adapter's narrow quote repair and for "one record's broken
    body never aborts the crawl".
  - `script/search.php` — the site's query interface, not a delivery of
    records; not taken.
  - A record whose segments carry text in neither the paleography nor the
    transliteration is skipped by rule at discover and counted; no such
    record is known before the first crawl (the test builds one from 103).

Reconciliation: the count's 118 records (81 + 31 + 6 + 0) = the lists' 118
ids; the crawl reconciles held + ledgered against them.

## Refresh

GET the count, the four lists and, for 10, 43, 50, 59, 96 and 103, the three
record answers; trim `extracts.json` of 10, 43, 50 and 59 to the counts above.
