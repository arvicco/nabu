# meroitic-griffith fixtures

Retrieved 2026-12-24 from github.com/MikeKovetsky/meroitic at commit
`145af0836c071e7c9796d37d4b36add00d347c8a` (main, pushed 2026-11-18, the
last push; 299 commits, no force-push in the repository's activity log).
The fixture tree `tree/` mirrors the adapter's workdir: one subdir per
pinned file, the file under its upstream name.

Licence: `LICENSE-DATA.md` (copied whole as `tree/licence/LICENSE-DATA.md`):
"Everything in this repository that is not code is licensed under Creative
Commons Attribution 4.0 International (CC BY 4.0), except the third-party
material listed below." The code is MIT. Cite as Mike Kovetsky, *Meroitic
with Opus 5.5* (2026). The readings are F. Ll. Griffith's (1911–1925,
public domain); the transcriptions are a language model's reading of page
images, never proofread.

Upstream advertises (`data/INDEX.md`): 652 inscriptions in the catalogue,
"the text of the readings that are open (396)"; `LICENSE-DATA.md`: 152
printed-type inscriptions, 151 Karanòg inscriptions, the Akinidad stela;
`data/expansion/jea/README.md`: 46 ostraca; `data/expansion/faras/README.md`:
46 Faras texts. 152 + 151 + 1 + 46 + 46 = 396.

## Delivery grains

| upstream path | rows | what | adapter |
|---|---|---|---|
| `data/expansion/griffith_mi1a.jsonl`, `mi1b`, `mi2a`, `mi2b` | 31, 28, 30, 31 | Meroitic Inscriptions I–II, Griffith's type | TAKEN — a document per row |
| `data/expansion/griffith_meroe.jsonl` | 32 | Meroë (1911), type | TAKEN |
| `data/expansion/karanog/griffith_karanog.jsonl` | 151 | Karanòg and Shablûl hand copies | TAKEN |
| `data/expansion/jea/griffith_jea4.jsonl` | 1 | the Akinidad stela, JEA 4 (1917), 42 lines | TAKEN — a passage per line |
| `data/expansion/jea/griffith_jea11.jsonl` | 46 | the ostraca of JEA 11 (1925), 76 lines | TAKEN — a passage per line |
| `data/expansion/faras/griffith_faras.jsonl` | 46 | the Faras funerary texts (1922), hand copies | TAKEN |
| `data/inscriptions.jsonl` | 652 | the project's catalogue (ids, kind, every reading's licence) | FETCHED, SKIPPED BY RULE — joined for each inscription's id and kind |
| `LICENSE-DATA.md` | | the data licence | FETCHED, SKIPPED BY RULE |
| `data/expansion/pilot.jsonl` | 20 | the reading pilot: FHN III readings (all rights reserved) quoted as ground truth — the licence's carve-out | NOT FETCHED; SKIPPED BY RULE if present |
| `karanog/refs`, `readings`, `second_reading`; `faras/readings`, `second`, `settled.jsonl`, `verdicts.jsonl`; `jea/sayce_rem1003.json` and the `.txt` typings | | the readers' working files, Sayce's word table of REM 1003, the typed pages | NOT FETCHED |
| `README.md`, `REPORT.md`, `data/discovery/`, `docs/`, `runs/`, `src/`, `tests/` | | write-ups, experiments, code | NOT FETCHED |

## The trims (whole JSONL lines, verbatim)

- `tree/mi1a/griffith_mi1a.jsonl` — Griffith nos. 3 and 6 (Naga).
- `tree/mi1b/griffith_mi1b.jsonl` — no. 39.
- `tree/mi2a/griffith_mi2a.jsonl` — REM 0091a and 0091c (the lettered parts).
- `tree/mi2b/griffith_mi2b.jsonl` — nos. 131 and 133 (site "Not stated").
- `tree/meroe/griffith_meroe.jsonl` — nos. 23 and 24 (no REM number).
- `tree/karanog/griffith_karanog.jsonl` — Karanòg 1 and Shablûl 1.
- `tree/jea4/griffith_jea4.jsonl` — the whole file (one row).
- `tree/jea11/griffith_jea11.jsonl` — F.O. 1 and B.O. 1.
- `tree/faras/griffith_faras.jsonl` — Faras 1 and 44.
- `tree/index/inscriptions.jsonl` — the 16 catalogue rows whose open
  reading is one of the rows above, plus the first row with no open
  reading (REM 0047A, closed readings only, no text).
- `tree/licence/LICENSE-DATA.md` — verbatim.
- `tree/pilot/pilot.jsonl` — the rejected grain's specimen: its fifth row
  (Kar. 1, key words from Griffith's own catalogue, no FHN text).

Rows were chosen so the fixture carries no quotation of the closed
editions: the rows' `notes` field quotes them in places, and the adapter
leaves that field out.
