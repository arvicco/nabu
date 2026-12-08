# memo fixtures

MeMo corpus v1.1 (Measuring Modernity, University of Copenhagen), the Hugging
Face dataset `MiMe-MeMo/Corpus-v1.1` at revision
`7205897f1f3ee65e296072f3e96d49488e54e8ce` (main; last modified 2024-02-16).
Retrieved 2026-12-08 from the revision-pinned resolve URLs
`https://huggingface.co/datasets/MiMe-MeMo/Corpus-v1.1/resolve/7205897f1f3ee65e296072f3e96d49488e54e8ce/<path>`
and the tree API
`https://huggingface.co/api/datasets/MiMe-MeMo/Corpus-v1.1/tree/7205897f1f3ee65e296072f3e96d49488e54e8ce[/texts|/normalized]`.
Licence: cc-by-4.0 (the dataset card's license field).

The directory is laid out as the adapter's own fetch materializes it.

## Upstream's delivery grains

| Grain | Upstream | Taken? | Specimen here |
|---|---|---|---|
| `texts/<stem>.txt` — one volume's OCR-corrected text, lines as printed, pages split by blank lines | 858 files, 331,119,362 bytes | **TAKEN**: one document per file, one passage per page | four volumes (below) |
| `normalized/<stem>.txt` — the same volume in modern spelling | 858 files | skipped by rule (counted from the listing, never fetched) | `normalized/1887_NielsenC_Rejsen.txt` |
| `memo_all.vrt` — the whole corpus as one CWB vertical file (tokens, lemma, POS, page/line counters) | 1 file, 2,499,648,885 bytes (LFS) | skipped by rule (counted, never fetched) | `memo_all.vrt` (its first 15 lines) |
| `MeMo-corpus-metadata-v1.1-2023-06-20.csv` — the catalogue, one row per volume (915 rows) | 1 file | read as document metadata | the header + 6 rows |
| `MeMo-corpus-metadata-v1.1-2023-06-20.schema.csv`, `.xlsx`, `README.md` (the card), `.gitattributes` | | not text; the card lands as `dataset-card.md`, the schema is fetched, the rest not walked | `dataset-card.md` (its first 12 lines) |

`hf-tree.json` is the pinned listing as fetch writes it, cut to the files
above: every entry's path, git blob sha, size (and the VRT's LFS sha256) is
upstream's, verbatim from the tree API. The trimmed files below no longer
match those blob shas; discover never checks them (fetch does, and its test
serves the fixture bytes with matching shas).

## Files

- `texts/1887_NielsenC_Rejsen.txt` — Cathinka Nielsen, *Rejsen. En allegorisk
  Fortælling* (1887; a woman, Danish, Antikva): page 1 and the last page (14).
- `texts/1890_Drachmann_Forskrevet_1.txt` and `_2.txt` — Holger Drachmann,
  *Forskrevet* (1890), the two volumes of one novel. Volume 1: pages 1, 74–75
  (joined by a break of three newlines), 211–212 (a break of four newlines
  after the "ANDEN BOG" page) and the empty segment after the final page;
  volume 2: page 1 and the final empty segment.
- `texts/1895_LieJ_NaarSolGaarNed.txt` — Jonas Lie, *Naar Sol gaar ned*
  (1895; Norwegian): one of the 15 files of the v1.1 reprocessing, whose every
  page opens with U+FEFF — the first ten segments (four BOM-only pages, the
  half-title, a BOM-only page, the title page, the rights notice, chapter I's
  first two pages) and the last two (a BOM-only page and the empty end).
- `normalized/1887_NielsenC_Rejsen.txt` — the normalized twin's page 1.
- `MeMo-corpus-metadata-v1.1-2023-06-20.csv` — byte-identical lines of the
  real catalogue: the header, the four fixture volumes' rows, a row naming no
  file (Brandis, *Triumf*, never received) and a row whose file the release
  does not ship (Bjørnson, *Synnøve Solbakken*, marked discard: a reprint).

Trim facts: pages were cut at upstream's own page breaks (whole pages only;
the joins between kept stretches are a single blank line). Upstream ends
every text line with a space and writes the BOM-only pages as "U+FEFF space";
the checked-in text files carry those lines WITHOUT the trailing space (and
the BOM-only lines as empty lines) — the authoring tools strip trailing
whitespace. The adapter drops trailing spaces and treats a BOM-only page as
blank, so the parsed passage TEXTS are identical to the untrimmed pages'.
The U+FEFF opening each page with text is kept. One consequence for the Lie
file: its BOM-only pages, written as empty lines, merge into the blank runs,
so the fixture's page NUMBERS shift (the half-title is page 2 here — the
empty opening segment is page 1 — and page 5 upstream); the test pins the
fixture's numbers and covers numbered BOM-only pages with a tmp file.
