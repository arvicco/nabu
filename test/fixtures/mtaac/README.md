# MTAAC gold corpus fixtures

Real upstream files from the MTAAC gold corpus (CLAUDE.md fixture rules:
real files only, here whole and byte-verbatim, CRLF line ends and stray
header whitespace included).

- **Retrieved:** 2026-12-20, from
  <https://github.com/cdli-gh/mtaac_gold_corpus>, branch `workflow` (the
  default branch), commit `66e0643efd230401210e27db353ebb6d7228b1bb`
  (2021-12-15, the repository's last change).
- **License:** README: "To the extent possible under law, the person who
  associated CC0 with MTAAC Gold Corpus has waived all copyright and
  related or neighboring rights to MTAAC Gold Corpus"; LICENSE is the CC0
  1.0 legal code. The `morph/external` half is "released to the public
  domain just like the rest", with ETCSRI (Zólyomi, Tanos, Sövegjártó)
  credited as its origin. Cite Chiarcos et al., "Annotating a
  Low-Resource Language with LLOD Technology: Sumerian Morphology and
  Syntax", Information 9(11):290 (2018).
- **Layout:** mirrors upstream: `morph/<half>/<P-number>.conll`.

## Delivery grains (upstream serves)

| Grain | Upstream count (workflow @ 66e0643e) | Adapter |
|---|---|---|
| `morph/to_dict/<P>.conll` — one text, annotated by hand within MTAAC | 371 files, 16,037 word lines (README of 2020-11-21: 372 texts, 15,502 tokens) | **the document** (tablet line = passage), lemma convention `:manual` |
| `morph/external/<P>.conll` — one text, ETCSRI's annotation projected onto the CDLI transcription | 609 files, 9,075 word lines (README: 610 texts, 9,075 tokens); 3 of the files are the header alone | **the document**, lemma convention `:etcsri`; the header-only files skipped by rule at parse |
| `morph/to_annotate/<P>.conll` — a text queued for annotation: word ids and forms only | 3,075 files | **skipped by rule** (`discovery_skips`), no annotation to load |
| `morph/to_dict/reduce-to-first.sh`, `morph/progress.json`, `morph/settings.json` | 3 files | tooling and the annotation tool's state, read by no code |
| `README.md`, `LICENSE`, `CONTRIBUTORS.txt` | 3 files | read by no code |

The `master` branch is an older state (202 to_dict files, no external
half) and is not taken.

## Files

| Fixture | Lines | Role |
|---|---|---|
| `morph/to_dict/P100065.conll` | 18 | a hand-annotated Ur III loan (AAS 078); held as Oracc `epsd2/admin/ur3` P100065 — 17 of its 18 lines read identically there (r.6: MTAAC igi, Oracc iti); a seal surface (`s1.`) |
| `morph/to_dict/P100188.conll` | 5 | broken words `x` / `...` with the empty segmentation `_[_]`; trailing tabs after the `#new_text=` header |
| `morph/to_dict/P100723.conll` | 10 | a row of seven `_` cells between two lines — no word, read as nothing |
| `morph/to_dict/P101791.conll` | 8 | CRLF line ends on some lines; one word whose SEGM and XPOSTAG cells are shifted (`[dub-ba]` / `dub[tablet]-ak`) |
| `morph/to_dict/P102295.conll` | 19 | a `#new_text=` header with a leading space |
| `morph/external/P216736.conll` | 10 | an ETCSRI-derived text (`#source: … annotation: ETCSRI (Q001444)`, MISC `E`): stems written as transliterations (`da-da[3]`) |
| `morph/external/P432299.conll` | 0 | one of three external files that are the header alone: skipped by rule at parse (`Nabu::DocumentSkipped`), never quarantined |
| `morph/to_annotate/P456808.conll` | 1 | the rejected grain: a queued text with no annotation |
| `morph/to_dict/reduce-to-first.sh` | — | upstream tooling beside the texts (not a `.conll` file) |
