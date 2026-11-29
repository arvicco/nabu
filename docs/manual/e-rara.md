# e-rara — acquisition

e-rara.ch is the platform for digitized rare books from Swiss libraries,
run by the ETH Library Zurich on a Visual Library server. Its pre-1800
Latin and Greek titles — the holdings of the Universitätsbibliothek
Basel, the Zentralbibliothek Zürich, the ETH Library, the Bibliothèque
de Genève and the other Swiss partner libraries — are harvested by the
adapter (`Nabu::Adapters::ERara`) over e-rara's public routes: the
OAI-PMH MODS record and the per-title plain text of every listed title.

What the adapter cannot fetch is the census: e-rara delivered the list
of those titles by email on 2026-11-25, as one semicolon-separated CSV.
The list has no URL, so it enters the library through the Manual
Adapter pattern: a human drops the file once, and every later sync
crawls from it unattended. The adapter prints this same instruction
card until the list is dropped.

## License — research_private

e-rara granted, by email on 2026-11-25, an OAI-PMH harvest of these
titles for a non-commercial research library, at up to 10 requests per
second, reduced on any trouble. The adapter keeps to 2 requests per
second and stops a slice at once on HTTP 429 or 503. The library holds
the harvest locally and never redistributes it (`research_private`).

Every title also carries e-rara's own rights statement (the MODS
`accessCondition`), which the adapter records per document as metadata
`rights` / `rights_url`: in the 196-record census sample of 2026-11-28,
"PDM 1.0" (Public Domain Mark) on 195 titles and "CC BY-SA 4.0" on one.
The test fixtures are drawn from such titles (see
`test/fixtures/e-rara/README.md`).

## Steps

1. Take the title list e-rara delivered by email on 2026-11-25
   (pre-latin-greek-1800.csv, ~3.6 MB, semicolon-separated, 29,444
   rows) — a newer list comes the same way, on request to e-rara.
2. Do not open and re-save it in a spreadsheet program — the file's
   bytes are the census.
3. Drop it under its delivered name as listed below; the crawl then
   fetches each listed title's record and text from e-rara.ch in paced
   slices.

Get it from: <https://www.e-rara.ch/>

Then place the download here:

- `incoming/e-rara/pre-latin-greek-1800.csv` — e-rara's list of its
  pre-1800 Latin/Greek titles (the `tcaption;type;otid;…` header).

Re-run `nabu sync e-rara` once the file is in place. The adapter
validates it (the header line and at least one anchored
`<title>;<type>;<otid>;` row — a saved web page or a list re-saved with
another separator is refused), attics any prior list, moves the file
into `canonical/e-rara/` and stamps `.manual-fetch.json` provenance.
The same sync then runs the first slice of the crawl.

## The list

UTF-8 with a byte-order mark, CRLF line ends, header
`tcaption;type;otid;release.value;idx.language;idx.date;parent.type;parent.caption;;`.
A title holding semicolons or quotation-mark runs breaks the CSV
quoting, and three rows lose a field, so the adapter reads each row by
its anchor — the first `;<type>;<otid>;` run — and classifies the
fields after it by shape (release value, language codes, year). The
2026-11-25 list: 29,444 rows, 29,444 distinct otids — book 21,861 ·
cartographic 6,861 · multivolumework 645 · illustration_document 51 ·
notated_music 17 · fulltome 7 · journal 2.

## What to expect

- **book / fulltome / notated_music** rows are titles: two requests each
  (the plain text, then the MODS record); a title without OCR answers
  404 on the text route and is ledgered `no-text` (about one book in
  six in the census sample).
- **multivolumework / journal** rows are expanded: the works lane
  fetches the work's METS once, and each volume it points at joins the
  crawl as its own title (a work's own plain text is its volumes' texts
  joined, so the work itself is never a document).
- **cartographic / illustration_document** rows are single sheets with
  no OCR route: skipped by rule and counted in the sync's discovery
  accounting, never fetched.

One document per title or volume (`urn:nabu:e-rara:<otid>`), one passage
per page that carries text, cited by its ordinal among those pages
(`urn:nabu:e-rara:<otid>:<n>`). The text is e-rara's uncorrected OCR
(`text_nature` machine-ocr). The whole list is a multi-phase crawl:
about 45,000 requests (~6 hours of pace at 2 requests per second, plus
transfer of roughly 9 GB of text), in slices of 1,000 titles.

## Refresh

A newer list (e-rara adds titles) is dropped under the same name — the
held one is atticked; titles already held are never re-fetched.

## Credit

e-rara.ch (ETH Library Zurich) and the holding library named on each
title (metadata `holding_library`); each title's DOI permalink is in
metadata `permalink`.
