# polyglotta-tlb fixture

REAL pages of the Thesaurus Literaturae Buddhicae (TLB), the Buddhist
library of the Bibliotheca Polyglotta (University of Oslo, ed. Jens
Braarvig), https://polyglotta.uio.no/ — retrieved 2026-12-25. Terms, on the
TLB library page (pinned here): "The copyrights for all the texts in the Bibliotheca
Polyglotta belong to Jens Braarvig and the Norwegian Institute of
Philology. Any fair use of the texts is allowed under general Open Access
conditions." — open access with credit (class attribution).

robots.txt answers 404 (no rules); no crawl delay is stated.

## Delivery grains

- The library page, `index.php?page=library&bid=2` — the TLB's list of
  texts (96 distinct `page=volume&vid=<n>` links in its left column). A
  census, never a document: the adapter writes it to `map/library.html`.
  Pinned whole: `map/library.html`.
- The volume page, `index.php?page=volume&vid=<n>` — the text's
  introduction, abbreviations, bibliography and contents tree. Not taken:
  editorial prose about the text; the version labels the adapter needs ride
  the full-text page too.
- The sentence view, `index.php?page=record&vid=<n>&mid=<record>` — ONE
  aligned sentence in every version. Not taken: the same records as the
  full-text page, one request per sentence (thousands per text).
- The full-text view, `index.php?page=fulltext&vid=<n>&view=fulltext` —
  TAKEN: the whole text in one page, every version a column. The first
  block (`div.BolkContainer`, double-quoted class) holds one header cell
  per version (`page=source&…&tvid=<version>` link with the version label,
  e.g. "Chi: Xuanzang 玄奘 (649CE) T.251 848c4 - 848c23"); every later
  block is one section, its columns in header order, each column holding
  one `span.paragraph` per sentence record — the columns of a block carry
  the same number of spans, so sentence n of the text is the n-th span
  across the blocks in every version. The header link's `mid` is the first
  sentence's record id; record ids run on by one (checked on two texts:
  vid 1175 and the 2000th sentence of vid 1183, record 2002423).
- The image view and the search: not taken.

Pinned under `texts/<vid>.html` (the adapter's workdir layout). Trimmed
byte-level: a contiguous run of whole content blocks is cut out between
the first few and the last one, the rest of the page as served.

- `1175.html` — PP: Prajñāpāramitāhṛdaya (the Heart Sūtra): sixteen
  versions — four Sanskrit (Vaidya, Conze, short and long), seven Chinese
  (Kumārajīva T.250 … Dānapāla T.257, each with its date), two Tibetan
  (Dunhuang, the Kangyur), three English (left out as modern). The first
  eight content blocks and the last (empty) one.
- `1183.html` — Akṣayamatinirdeśa: Braarvig's Tibetan, the reconstructed
  Sanskrit ("San rec", REJECTED by rule as a modern reconstruction), his
  English (left out), the Tibetan ṭīkā, two Chinese (T. 403, T. 397(13)).
  The first four content blocks and the last.
- `843.html` — TYKYN (the Uyghur tale of the good and the bad prince):
  Uyghur transliteration and normalised text, the Chinese T. 156, the
  French of Hamilton (left out as modern). Whole; one ragged block (an
  extra empty column).
- `339.html` — MSV 3,01: Bhikṣuṇīvibhaṅga: a page WITHOUT a header block —
  one Tibetan version whose sentences are laid out over a varying number
  of columns per block. The first three content blocks and the last.
- `427.html` — MSV 1,11: Pāṇḍulohitakavastu: Sanskrit, Tibetan, and a
  "Comments" column (REJECTED by rule: editorial notes, though its cells
  carry the Sanskrit class). The first three content blocks and the last.
- `975.html` — Grammar of Buddhist Chinese: REJECTED by rule (a modern
  reference grammar, its columns Particle / Connotations / Examples). The
  first two content blocks and the last.

## Reconciliation

The library page lists 96 texts; the TLB's own description speaks of its
texts without a count (the acquisition census of 2026-12-25 said 97). The
adapter takes every listed text but the grammar; a text whose versions are
all modern or reconstructed is skipped by rule and counted.
