# CSEL (Open Greek and Latin csel-dev) fixtures

Real upstream samples from Open Greek and Latin's machine-corrected EpiDoc
of the Corpus Scriptorum Ecclesiasticorum Latinorum (CLAUDE.md fixture
rules), whole or trimmed but structurally intact.

- **Retrieved:** 2026-12-13, a clone of
  [OpenGreekAndLatin/csel-dev](https://github.com/OpenGreekAndLatin/csel-dev)
  at commit `2813e3a52b4206df0324299e5110e5bd0d95cee4` (2026-02-19; HEAD on
  2026-12-13).
- **License:** CC BY-SA 4.0 — every file's own teiHeader, verbatim:
  `<licence target="https://creativecommons.org/licenses/by-sa/4.0/">Available
  under a Creative Commons Attribution-ShareAlike 4.0 International
  License</licence>` (all 271 data/ headers read 2026-12-13, one wording).
  Attribution: University of Leipzig / Open Greek and Latin, and each CSEL
  volume's editors.
- **Layout:** mirrors upstream's `data/<textgroup>/<work>/` CapiTainS tree
  (textgroup and work `__cts__.xml` copied whole) and one `Volumes/`
  specimen.
- **Trim rule:** teiHeaders verbatim; the Josephus edition keeps the first
  three sections of book 1, the volume specimen only its header and the
  first work div's head. The other editions are whole.

## Delivery grains (upstream serves)

| Grain | Upstream count | Adapter |
|---|---|---|
| `data/` work-level edition `opp-lat<n>` | 271 (264 works, 67 textgroups) | **the document** — every edition of a work (the seven two-file works carry two different texts) |
| `data/` edition without the CC BY-SA 4.0 licence | 0 | skipped by rule (counted) |
| `Volumes/` volume-level TEI (whole printed CSEL volumes, with page figures) | 81 XML | rejected: outside the fetch's sparse cone; counted as rule skips where present |

## Files

| Path | Why it is here |
|---|---|
| `data/stoa0119/stoa002/stoa0119.stoa002.opp-lat1.xml` | Eugippius, *Epistula ad Probam* (CSEL 9.1, 1885/86) — one paragraph, the apparatus note |
| `data/stoa0224b/stoa003/stoa0224b.stoa003.opp-lat1.xml` | Paulinus of Périgueux, *De orantibus* (CSEL 16.1) — verse, `line` citation |
| `data/stoa0252/stoa006/stoa0252.stoa006.opp-lat1.xml` | Sedulius, *Epistola ad Macedonium* I (CSEL 10) |
| `data/stoa0252/stoa006/stoa0252.stoa006.opp-lat2.xml` | Sedulius, the second letter to Macedonius under the same work id — two editions of one work, both documents |
| `data/tlg0526/tlg003/tlg0526.tlg003.opp-lat1.xml` | Josephus, *Contra Apionem* in the Cassiodoran Latin (CSEL 37) — the one work filed under the greekLit namespace; `book.section` citation (trimmed) |
| `Volumes/CSEL49/CSEL49a.xml` | a volume-level file (CSEL 49, Victorinus of Poetovio) — the rejected grain (trimmed) |
