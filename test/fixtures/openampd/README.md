# openampd fixture

REAL, whole documents of OpenAMPD — the Open Archive of Middle Persian
Documents (UC Berkeley), https://mp.melc.berkeley.edu/exist/apps/OpenAMPD/ —
retrieved 2026-12-21 over its DTS API. Licence: the site footer, "OpenAMPD
© 2023–2024 CC BY-NC-SA 4.0" — redistributable with credit.

## Delivery grains

- The collection listing,
  `api/dts/collections?id=documents&page=<n>` — JSON, totalItems 152, ten
  members a page (pages 1–16, no next link). A census, never a document:
  the adapter walks it into `map/collection.json`. Pinned:
  `api/collection-page1.json`, page 1 byte-verbatim (it lists all four
  fixture documents).
- The document TEI,
  `api/dts/document?id=/db/apps/openampd-data/data/docs/<file>.xml` —
  TAKEN, one document each. Pinned, byte-verbatim, under
  `canonical/docs/` (the adapter's workdir layout):
  - `MP0415_Berlin15.xml` — a receipt on leather, German translation
    (Weber), dated 48 PY = 5 August 699 CE, shelfmark "None known";
  - `MP0022_Berk022.xml` — a čak on textile (Bancroft Library), the French
    translation one block on line 1;
  - `MP1024_Tab21.xml` — a Tabarestān letter of 755 CE, English
    translation with spanned lines ("8-9", "10-12" …);
  - `MP5650_QalehIrajO1.xml` — an ostracon from Qal‘eh Iraj, Julian date
    "Undated".
  - REJECTED by rule, the two held TEIs with no text line (copied
    byte-verbatim from the box's canonical copy of the 2026-12-21 crawl;
    the adapter skips them at discover and counts them in
    `discovery_skips`): `MP0424_Berlin24.xml` — the three layers, each
    one empty `<lb/>`; `MP3258_PPehl247b.xml` — "Weber did not prepare an
    edition of the text.", its layers commented out.
- The per-passage DTS navigation (`api/dts/navigation`, `…/document?ref=`):
  the same TEI cut by reference — another serialization, not taken.

The landing page states "152 Documents" — the count the crawl reconciles
against (held + ledgered = the listing's 152 ids).

## Refresh

GET page 1 of the collection and the four document URLs above; no trim.
