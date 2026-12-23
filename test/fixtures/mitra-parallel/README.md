# mitra-parallel fixtures

Records cut verbatim from MITRA-parallel v3 (Dharmamitra,
https://github.com/dharmamitra/mitra-parallel), retrieved 2026-12-23 at
commit `66a91947dab5c0fa9888c0301e600fa37b3d0214` from
`https://raw.githubusercontent.com/dharmamitra/mitra-parallel/<commit>/v3/<direction>_matches.ndjson.gz`.
Licence: CC BY-NC-SA 4.0 (the repository's LICENSE and README).

Each slice keeps whole NDJSON lines in their original file order and is
re-gzipped (mtime 0). The layout is the fetched tree's: one directory per
direction holding `<direction>_matches.ndjson.gz`; the tests copy it to a
temp dir and gunzip it into `ndjson/` with `MitraParallel.materialize!`,
as fetch does.

## Delivery grains

- **record** (one aligned bead: consecutive root segments ↔ consecutive
  parallel segments, both texts inline) — taken as the PASSAGE;
- **work pair** (the record's `filename` × its first parallel segment's
  file) — taken as the DOCUMENT, once per side;
- **direction file** — six in v3. Taken: `sa-bo`, `sa-zh`, `bo-zh`.
  Rejected: `bo-sa`, `zh-sa`, `zh-bo`, which hold the same beads with root
  and parallel swapped. Specimen: `zh-sa/zh-sa_matches.ndjson.gz` (its
  first two records, the mirror of `sa-zh`'s first two) — skipped by rule
  in `discovery_skips`.
- v1/ (TSV per pair) and v2/ are superseded releases and v2/evaluation,
  v1/eval third-party benchmark sets: not part of the v3 delivery, never
  fetched.

## What the slices cover

| file | lines kept (0-based, in the full file) | why |
|---|---|---|
| sa-zh | 36824 | a bead whose Chinese side crosses fascicles 429 → 431 |
| sa-zh | 211838 | a one-bead pair |
| sa-zh | 228768–228771, 229638–229641 | SA_K12_n2967u × ZH_T18_0885_004 in two runs, a bead of fascicle 005 between them |
| sa-zh | 237547 | a Sanskrit file id in IAST (SA_K12_Āgama_Mañjuśrīnāmasaṃgīti_Davidson_1981) |
| sa-bo | 51662–51665 | hyphenated Derge files (D0008-4, D0008-5), one bead crossing the volume break |
| sa-bo | 269631–269632 | a two-bead pair |
| sa-bo | 332422–332423 | a Tibetan file with a BDRC id (BO_T17_O2MS163914CZ189842) |
| bo-zh | 16895 | a one-bead pair |
| bo-zh | 36374 | a lettered Tōhoku number (D0007A-2) |
| bo-zh | 46411–46414, 46463–46465 | BO_K05_D0011 × ZH_T07_0220c_413 in two runs (trimmed), a bead of fascicle 410 between them |
| bo-zh | 709633–709634 | a BDRC work id on the root side (BO_T17_MW1PD95844_2595) |

14 work pairs → 28 documents.
