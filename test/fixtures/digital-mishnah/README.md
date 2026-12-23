# digital-mishnah fixtures — the Digital Mishnah witnesses

Retrieved 2026-12-20 from https://github.com/umd-mith/mishnah-data (branch
`master`, commit `39389be30e93032d722e8dd3b7bcdfe15e76a421`, last upstream
push 2022-04-06), raw files under
`https://raw.githubusercontent.com/umd-mith/mishnah-data/master/`. The tree
below keeps upstream's own layout.

Licence: per file, in each witness's `teiHeader/fileDesc/publicationStmt/
availability` (the repository has no LICENSE file), e.g. Kaufmann (S07326):

> This work is copyright Hayim Lapin and the Joseph and Rebecca Meyerhoff
> Center for Jewish Studies and licensed under a Creative Commons
> Attribution International 4.0 License (link
> `http://creativecommons.org/licenses/by/4.0//`)

The wording and the link disagree in a dozen files; the stricter governs
(`nc` over `attribution`). The fixtures carry each case: S07326 (BY 4.0
both ways → attribution), P179204 (wording "Attribution", link by-sa/4.0 →
attribution), S00483 (wording "Attribution International 4.0", link
by-nc/3.0 → nc), S01719 (wording "Attribution-NonCommercial 3.0", link
by/4.0 → nc), P1143297-eSc (BY-NC-SA 4.0 → nc), S07406 (BY-NC 3.0 → nc).
Both licence classes allow redistribution with credit, so the trims live in
the public tree. The ten witness files that state NO licence (S00912,
S04624, S04944, S07204, S07393–S07397, S08665) are taken as
`research_private` (private research only, never served or
redistributed); their specimens (S07393: no availability element; S04624:
an empty `<licence/>`) live in the restricted tree,
`local/fixtures/digital-mishnah/mishnah/`, never here — the tests that read
them skip when it is absent.

## Upstream's delivery grains (the whole tree, censused 2026-12-20)

1. **Witness file** — `mishnah/<siglum>.xml`, 51 files: one TEI file per
   witness (manuscript, Genizah fragment, print, or the Mishnah text of a
   Talmud manuscript/print). The body nests div1 (order) › div2 (tractate) ›
   div3 (chapter) › `<ab>` (one mishnah); each ab's `xml:id` is
   `<siglum>.<order>.<tractate>.<chapter>.<mishnah>` in the project's
   reference numbering. **THE ACCEPTED GRAIN.** The adapter's document is
   the witness × tractate (`urn:nabu:digital-mishnah:<siglum>:<tractate>`),
   the passage the mishnah (`…:<chapter>.<mishnah>`).
2. **Project files** in `mishnah/` — `index.xml`, `index-m.xml` (the
   reference skeleton), `ref.xml` (the reference text and witness list).
3. **Per-tractate splits** — `mishnah/<siglum>/` for P00001, P00002, S07319
   (16 files): the witness text again, split.
4. **Derivatives** — `mishnah/w-sep/` (109 word-separated copies),
   `mishnah/collations/` (20), `mishnah/ref/` (63) and `mishnah/ref-t/` (61,
   the Tosefta reference).
5. **The Tosefta** — `tosefta/` (127 files): another work.
6. **Support** — `standoff/` (613), `txt/` (64 plain-text exports),
   `tei-facs/` (1), `ography/` (2 authority lists), and the root furniture
   (README.MD, build.xml, build.properties, collection.xconf,
   plain_text_out.txt).

Upstream's count: 54 top-level files in `mishnah/` = 51 witness files taken
(41 licensed + 10 research_private) + 3 project files.

Every rejected grain is pinned here (the Tosefta's specimen in the
restricted tree) and skipped by rule (`discovery_skips`, one note per
group with its file count):

| path | grain | rule |
|---|---|---|
| `mishnah/index.xml`, `mishnah/index-m.xml`, `mishnah/ref.xml` | project files | `PROJECT_FILES` |
| `mishnah/S07326.xml` ab `S07326.3.8.1.1` | Kaufmann's "3.8" (עריות, after Qiddushin) | no tractate of the reference numbering |
| `mishnah/P00002/P00002-0410.xml` | per-tractate split | `mishnah/<siglum>/` |
| `mishnah/w-sep/S05134-w-sep.xml`, `mishnah/collations/3.1.11.1.xml`, `mishnah/ref/ref-0211.xml`, `mishnah/ref-t/ref-t-0110.xml` | derivatives | `REJECTED_DIRS` |
| `tosefta/S00040/S00040-0110.xml` — in the RESTRICTED tree, `local/fixtures/digital-mishnah/tosefta/S00040/`: the Vienna Tosefta file states no licence, so its bytes are never redistributed | Tosefta witness | `REJECTED_DIRS` |
| `standoff/mtalignment/mtalignment-6.1.21.xml`, `txt/vilna-plain-2.11.txt`, `tei-facs/facs-jpg_0033.jpg.xml`, `ography/places.xml` | support | `REJECTED_DIRS` |
| `build.xml` | root furniture | the `(root)` group (this README and manifest.yml join it in the fixture tree) |

## The trims

Witness files are cut at the element level (Nokogiri): the teiHeader stays
whole; in the body only the listed `<ab>` elements are kept, with their
div ancestors and the heads, trailers and page/column/line milestones
inside the kept divs; divs left without an ab are dropped. Serialization is
Nokogiri's (attribute quoting and empty-element forms may differ from
upstream's bytes; text content is untouched).

- `mishnah/S07326.xml` (Kaufmann A50) — Berakhot 1.1–1.3, Yevamot 12.1
  (`S07326.3.01.12.01`, the leading-zero id) and 12.2, and the "3.8" ab.
- `mishnah/S00483.xml` (Parma 3173) — Berakhot 1.1–1.3 and Makhshirin 5.2
  (`S00483.6.8.5.2`: a pointed `<orig>` beside its `<reg>`, not NFC-stable).
- `mishnah/P179204.xml` (the Vilna edition) — Berakhot 1.1–1.3 (empty
  `<pc/>` stops, the `<ref/>` scripture points).
- `mishnah/S07406.xml` (Vatican Ebr. 133, Mishnah from the Yerushalmi) —
  Berakhot 1.1–1.2 and Sotah 1.1 + 1.1d; the file holds TWO `<text>`
  elements upstream, both kept.
- `mishnah/P1143297-eSc.xml` (the Naples 1492 print, automatic
  transcription) — Berakhot 1.1–1.2 (an `<ab>` in the header notes).
- `mishnah/index-m.xml`, `mishnah/ref.xml` — the first ab; `mishnah/index.xml`
  — the first order's first tractate.
- `tei-facs/…`, `ography/places.xml` — the first children of each list.
- Whole files: `mishnah/S01719.xml` and every other specimen.
