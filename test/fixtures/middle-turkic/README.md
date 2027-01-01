# middle-turkic fixture

Real files from "A database of Middle Turkic documents" (László Károly and
Michał Németh, eds; Uppsala University), https://middleturkic.lingfil.uu.se/,
retrieved 2027-01-01 with a plain GET under the library's User-Agent.
Licence: Creative Commons Attribution 4.0 International (the home page and
every manuscript page's Licensing field).

The tree has the layout the fetch writes into `canonical/middle-turkic/`:

| Path | Upstream URL | Trim |
|---|---|---|
| `lists/khwarezmian-turkic.html` | `/manuscripts/khwarezmian-turkic` | verbatim (2 manuscripts) |
| `lists/middle-karaim.html` | `/manuscripts/middle-karaim` | verbatim (12 manuscripts) |
| `pages/khwarezmian-turkic/K1057.html` | `/manuscripts/khwarezmian-turkic/K1057` | verbatim |
| `pages/middle-karaim/JSul.III.02.html` | `/manuscripts/middle-karaim/JSul.III.02` | verbatim |
| `pages/middle-karaim/JSul.III.65.html` | `/manuscripts/middle-karaim/JSul.III.65` | verbatim |
| `transcripts/khwarezmian-turkic/K1057/001.000.html` | `/mstranscript?msNav=khwarezmian%20turkic&msName=K1057&msBook=1` | cut before folio 73r (folios 71v–72v kept, with the footnote on 71v and the two boxed tables), the closing markup and XML Source box kept |
| `transcripts/middle-karaim/JSul.III.65/017.001.html` | `…msName=JSul.III.65&msBook=17&msChapter=1` | verbatim (Esther 1) |
| `transcripts/middle-karaim/JSul.III.65/017.002.html` | `…msName=JSul.III.65&msBook=17&msChapter=2` | verbatim (Esther 2; opens mid-page with no folio heading) |
| `transcripts/middle-karaim/JSul.III.02/008.001.html` | `…msName=JSul.III.02&msBook=8&msChapter=1` | verbatim (Ruth 1) |
| `pages/khwarezmian-turkic/ONUk.html` | `/manuscripts/khwarezmian-turkic/ONUk` | verbatim (copied from the first sync's canonical tree, 2027-01-01) |
| `pages/middle-karaim/JSul.I.04.html` | `/manuscripts/middle-karaim/JSul.I.04` | verbatim (the same) |
| `transcripts/khwarezmian-turkic/ONUk/001.000.html` | `…msName=ONUk&msBook=1` | cut before folio 2r (folios 1r–1v kept), the closing markup and XML Source box kept |
| `transcripts/middle-karaim/JSul.I.04/018.001.html` | `…msName=JSul.I.04&msBook=18&msChapter=1` | verbatim (Job 1) |
| `transcripts/middle-karaim/JSul.III.65/017.000.html` | `…msName=JSul.III.65&msBook=17` (the book asked without a chapter) | verbatim — the REJECTED grain |

## Delivery grains upstream serves

- the two set lists (accepted, fetch only: they name the manuscripts);
- one manuscript page per manuscript (accepted: the Description tab and the
  book selector with each book's chapter count);
- transcription fragments, one per chapter (one per book for unchaptered
  books) — accepted, the text;
- a fragment that answers "Transcription Is Not Available!" — rejected,
  skipped by rule (pinned: `017.000.html`);
- translation and parallel fragments (`&type=translation`,
  `&type=parallel`) — never fetched; none carries text (the Translation tab
  is disabled on every page);
- the EpiDoc files behind the pages (a description XML per manuscript and
  one XML per chapter, under `/fileadmin/user_upload/manuscripts/`) — not
  fetched; the fragments render the same transcription line for line;
- facsimile images, the lexicon, the comparison view and the search form —
  never fetched.

## Upstream quirks the fixture pins

- A folio heading sometimes stays open over the rows that follow it
  (K1057: `<h5>72r<tr>…</h5>`), so the parser reads document order, not
  nesting.
- A chapter that opens mid-page prints no folio heading and numbers its
  lines on from the page (Esther 2 opens at line "…13" of the page Esther 1
  ended on).
- A folio label can repeat inside one chapter (Esther 1: 5r, 5v, 6r, 5v).
- ONUk (and ADub.III.73) put the folio label inside the facsimile link,
  `<h5><a class="open-image" data-facs="ONUk.1v.jpg">1v</a></h5>`.
- JSul.I.04 (the Lutsk Job of 1814) has no line-index cells: each folio is
  one running row of numbered verses, `<tr><td colspan="2">[1] …</td></tr>`.
