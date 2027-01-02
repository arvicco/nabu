# hetkonk fixtures

Trimmed from a REAL answer of the Konkordanz der hethitischen
Keilschrifttafeln (S. Košak, Hethitologie-Portal Mainz), retrieved
2027-01-01: the query form's POST to
`https://hethport.net/hetkonk/hetkonk_abfrage.php` with `xcthspan=7`
(VIII. Kultinventare, CTH 501–530), every other field empty and
`xsortix=0` — exactly the request `Adapters::Hetkonk#fetch` sends and the
file name it writes (`span-07.html`). The full answer held 687 lead rows
and 105 join-member rows, 739,973 bytes, and closed with
"(Oben 687 Tafeln, 792 Fragmente)".

## Delivery grains upstream serves

- **The query answer** (POST to `hetkonk_abfrage.php`): an HTML table of
  every fragment the query matches. TAKEN, one answer per CTH span
  (the form's thirteen "CTH-Bereich" values, 0–12).
- **The per-fragment page** (`hetkonk_abfrage.php?iv=<inventory>` or
  `?p=<publication>`): the same rows for one tablet and its joins.
  Rejected: the span answers carry the same rows in thirteen requests
  instead of tens of thousands.
- **The query form** (`hetkonk_abfrageF.php`), the introduction and the
  abbreviation list (`hetkonkabkrz.html`): no catalogue rows. Rejected.
- No export file or dump is offered.

A module mints no documents, so there are no rejected-grain specimens to
skip at discovery; the adapter's discover yields nothing.

## What the kept rows pin

- `7/b` KBo 39.49 — a lead row: findspot "Bk. A: gr. Gebäude, Raum 4"
  (a Büyükkale area of the capital), script "jh.", CTH "530.123".
- `460/c` KBo 40.44 — script "k.A." (no date) with a findspot.
- `2661/c` KBo 41.61 — a questioned class, "mh.?".
- `385/d` KBo 16.72 with its join member 439/d — "ah." (Old Script).
- `459/e` KBo 16.74 — findspot "---: Gekauft." (unknown), script "mh.".
- `2151/g` KBo 13.251 with member `(+)Bo 1903` IBoT 2.104 — findspot
  "HaH *: Fundort bestimmt durch Join".
- `677/v` KBo 57.113 with seven members, among them `+VAT 13040`
  KUB 25.23 (the lead siglum of tlhdig's KUB 25.23+ cult inventory) and
  `(+)Bo 8300` DBH 43/2.26 (a slash siglum) and two members with no
  publication.
- `AnAr 10871` ABoT 2.118 — findspot ".".
- `Bo 3896` — an unpublished fragment (publication "."), keyed by its
  inventory number.
- `Bo 4686` DBH 46/2.22 — findspot "Ḫattuša".
- `Kp 14/95` DAAM 1.36 with ten members — findspot Kayalıpınar, "sjh.".
- `KuT 27` KuSa 1/1.5 — findspot "Kuşaklı A: …", "sjh.".

Trim rule: the page head (the portal's menu), the table head, every kept
row group and the closing count line are byte-verbatim; only the other
row groups are dropped, so the count line still states upstream's
census and no longer matches the kept rows (the fetch test restates it
for a complete answer). Never hand-edit; re-trim from a fresh answer.
