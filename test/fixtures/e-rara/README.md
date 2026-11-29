# e-rara fixtures

Real captures, retrieved 2026-11-28 (the list: e-rara's own delivery of
2026-11-25). The fixture tree has the shape the adapter's fetch leaves in
`canonical/e-rara/`. Every title here carries e-rara's own rights
statement in its record: PDM 1.0 (Public Domain Mark) for the four books,
CC BY-SA 4.0 for the Pliny volume (credit: e-rara.ch and the Bibliothèque
de Genève, BGE Su 3987, DOI 10.3931/e-rara-56676).

## Upstream's delivery grains (enumerated at fixture time)

| Grain | Where | Taken? |
|---|---|---|
| The title list (CSV, 29,444 rows) | delivered by e-rara by email, 2026-11-25 — no URL | **yes, as the census** (a ManualDrop file) |
| Per-title OAI-PMH record, MODS | `https://www.e-rara.ch/oai?verb=GetRecord&metadataPrefix=mods&identifier=oai:www.e-rara.ch:<otid>` | **yes** — `records/<otid>.xml` |
| Per-title OAI-PMH record, METS (the MODS + page structure, ~1.3 KB per page) | `…&metadataPrefix=mets…` | only for a multi-volume work or journal — `works/<otid>.xml`, its volume links (no pages of its own) |
| Per-title plain text (the text-bearing pages joined by a blank line; 404 = no OCR) | `https://www.e-rara.ch/download/fulltext/plain/<otid>` | **yes — the document grain is the title; one passage per block (page)** |
| Per-page ALTO / per-page plain text | `https://www.e-rara.ch/download/fulltext/alto3/<pageid>`, `…/plain/<pageid>` | no — one request per page (median 72, mean 235 pages per book); the per-title text has the same page blocks (checked on three titles) |
| Images, PDF, oai_dc / rawmods / epicur records | `download/webcache/…`, `download/pdf/<otid>`, the other OAI prefixes | no — not text, or the same record thinner |
| List types cartographic / illustration_document (single sheets) | the list | no — no OCR route (all 20 sampled answered 404); skipped by rule, counted |
| List types multivolumework / journal | the list | expanded to their volumes, never a document themselves |

## Files

- `pre-latin-greek-1800.csv` — the list's header + 13 WHOLE rows,
  verbatim (BOM and CRLF kept), cut from the delivered 29,444-row file:
  - `19625882` book — the 1679 Basel congratulation print for Johann
    Rudolf Wettstein, Latin + Greek (held below);
  - `6100348` book — Joachim Colbe, *Theses de phthisi*, Basel 1614 (held);
  - `15317116` multivolumework — Pliny, *Historiae mundi libri XXXVII*,
    Geneva 1601 (its METS and volume 1 held);
  - `15039349` book — the 1713 *Charta volans* (Leibniz/Newton): the
    title WITHOUT machine text — its text route answers the 404 kept in
    `responses/no-text-404.html` (the rejected-grain specimen);
  - `29775217` cartographic and `29963127` illustration_document — the
    rejected single-sheet grains (rows only; never fetched);
  - `1470459` journal + its two parts `1459225` / `2425875` (book rows
    whose parent.type is journal);
  - `4713190` fulltome — a volume whose work is also listed;
  - `17171302` book — a row broken by semicolons in its title, which
    also lost its language field (the anchor-read specimen);
  - `150752` book — Dionysius Periegetes, *Oikoumenes periegesis* with
    Aratus and Proclus, Basel 1523, record languages grc + lat (held: the
    page-script specimen — Latin preface pages, Greek text pages, a mixed
    title page and short noise pages);
  - `884441` book — *Galeomyomachia*, Basel 1518, record language grc
    alone (held: the bad-OCR specimen — Greek type read without one Greek
    letter).
- `records/19625882.xml`, `records/6100348.xml`, `records/15317117.xml`,
  `records/150752.xml`, `records/884441.xml` —
  WHOLE OAI-PMH GetRecord answers, metadataPrefix mods.
- `text/19625882.txt` — WHOLE (7 page blocks); `text/15317117.txt` — WHOLE
  (1 page block); `text/6100348.txt` — TRIMMED to its first 4 of 8 page
  blocks (cut at a blank-line page boundary); `text/150752.txt` — TRIMMED
  to its first 8 of 275 page blocks; `text/884441.txt` — TRIMMED to its
  first 3 of 25 page blocks. These two were copied 2026-11-29 from the held
  `canonical/e-rara/` asset (the crawl of 2026-11-28): records whole, texts
  cut to their first N blocks at a blank-line boundary, bytes unchanged.
- `works/15317116.xml` — WHOLE OAI-PMH GetRecord answer, metadataPrefix
  mets: the work's logical structMap with its three volume links.
- `responses/no-text-404.html` — WHOLE: the text route's answer for
  `15039349` (HTTP 404, e-rara's error page).
- `responses/oai-iddoesnotexist.xml` — WHOLE: the OAI answer for an
  unknown identifier (HTTP 200, `<error code="idDoesNotExist">`).
