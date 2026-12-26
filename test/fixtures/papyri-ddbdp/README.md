# DDbDP (Papyri.info) fixtures — quarantine-class and apparatus exemplars

Real EpiDoc documents for the P5-1 restart-aware minting fix and the P6-2
cancelled-document class. First copied 2026-07-04 from the locally synced
canonical snapshot; **re-cut 2026-10-14** in upstream's post-switchover
layout, byte-identical to the blobs of upstream commit
`8f7ed7085c4ed9055c239800286d3a6c3bc2a79f` (master, 2026-10-13; original
upstream: [papyri/idp.data](https://github.com/papyri/idp.data)), extracted
from the git objects already fetched into `canonical/papyri-ddbdp/.git`.
All files are small and kept **whole** (CLAUDE.md fixture rules: real
upstream samples, structurally intact, never hand-written). Each re-cut file
parses to exactly the urn, passages and outcome its pre-switchover
predecessor did.

The clean-parse fixtures and the conformance workdir live in
`test/fixtures/ddbdp/`; this directory holds the quarantine-class exemplars.

- **Layout:** mirrors upstream under `DDbDP/<HGV-thousand>/<HGV>.xml` and
  `Historical/<collection>/(<volume>/)?<number>.xml`.

## Files (whole)

| Path | ddb-hybrid | Class it exemplifies |
|---|---|---|
| `DDbDP/25/25457.xml` | `aegyptus;89;240` | **Line-number restart** (12,288 docs at the 2026-07-04 sync): one flat `<ab>`, NO textpart divs, `<lb n="1"/>` twice (lost-line marker block, then main text 1–11) and `<lb n="11"/>` twice → duplicate passage urns before P5-1. Now mints implicit blocks `:1`, `:b2:1`…`:b2:11`, `:b3:11`. |
| `Historical/aegyptus/89/240.xml` | `aegyptus;89;240` | The same edition's **historical copy**, also text-bearing: pins the discover precedence (the curated `DDbDP/` copy wins; one urn, one ref). |
| `Historical/chrest.wilck/101.xml` | `chrest.wilck;;101` | **Text-less stub** (9,351 docs at the 2026-07-04 sync): literally empty `<ab/>`; the body `<ref type="reprint-in">` points at the republication (P.Enteux. 13). The parser must KEEP refusing it ("no citable lines"); the adapter now skips such stubs at discover. Upstream no longer carries this hybrid in `DDbDP/` at all. |
| `DDbDP/73/73640.xml` | `o.claud;3;457` | **Cancelled-but-legible document** (P6-2, ~40 docs): every line sits inside `<del rend="erasure">` — an ancient cancellation, fully legible and fully edited; renders in Leiden double brackets `⟦…⟧` with a `"cancelled"` annotation. |
| `DDbDP/35/35046.xml` | `p.select;;16` | **Apparatus exemplar** (the `<app>` layer): 19 editorial/alternative apps — `<lem resp>` against up to four `<rdg>`s with their own `@resp`, an empty `<rdg/>`, apps nested inside lemmas and inside readings (two levels deep on line 7), readings carrying `<choice>`/`<gap>`/`<expan>`, and a lemma/reading pair spanning the line 19→20 break. |
| `DDbDP/135/135776.xml` | `sb;30;17872` | **Apparatus line breaks**: a two-line alternative whose lemma breaks with a plain `<lb>` and whose reading breaks twice with `<lb break="no"/>` (rendered " \| " vs glued "\|"). |

### The apparatus exemplars — recipe (2026-10-20)

Both copied **whole**, byte-identical, from the canonical working tree
(`canonical/papyri-ddbdp/`, upstream commit
`91611a190d29b584ca2df01712888ac843e8ef89`), chosen by a Nokogiri census
over every `DDbDP/` file carrying `<rdg>`: rank files by how many
apparatus shapes they exhibit (multi-reading app, `<lb>` in lemma, `<lb>`
in reading, app inside lemma, app inside reading, empty reading, reading
`@resp`, editorial and alternative types), then by size — `35046.xml`
(16.8 KB) is the smallest file showing all nine; `135776.xml` (2.6 KB) is
the smallest hit of a single-line grep for a `<rdg>` carrying `<lb break="no"/>`. To re-cut: copy the
same paths from `canonical/papyri-ddbdp/DDbDP/`.

## License (recorded exactly)

Per-document `<availability>` (the same statement in all six; line wrapping varies):
> © Duke Databank of Documentary Papyri. This work is licensed under a
> Creative Commons Attribution 3.0 License.

license_class `attribution`.

## Text-less editions past the discover probe (added 2026-11-13, under `textless/`)

Copied whole, byte-identical, from the canonical working tree
(`canonical/papyri-ddbdp/`, upstream commit
`cba513a24dbd6cafbe0a86faa680709206718bf5`). They live under `textless/`
so the discover walk over this directory (which reads only `DDbDP/`,
`Historical/` and `DCLP/` at the root) is unchanged; the tests build their
refs directly.

| Path | idno | Class it exemplifies |
|---|---|---|
| `textless/Historical/p.tebt/1/210.xml` | ddb-hybrid `p.tebt;1;210` | **Pointer-note stub**: `<ab><lb n="1"/><note>PTebt 1.210 reprinted in Chrest.Wilck. 327</note></ab>` — passes the `<lb>` probe, carries no text. SKIPPED BY RULE at parse. |
| `textless/DCLP/109/109580.xml` | dclp `109580` | **Figure-only stub** (an ostracon drawing): `<lb n="1"/><figure><figDesc>drawing</figDesc></figure>` — passes the DCLP text-node probe through the figDesc. SKIPPED BY RULE at parse. |
| `textless/DDbDP/31/31692.xml` | ddb-hybrid `p.leipz;;19v` | **Glyph-only edition** (`<g type="tachygraphic-marks"/>` under textpart `v`): a symbol is content, so it is NOT a stub — the boundary case that must still QUARANTINE ("no citable lines"). |

At the 2026-11-13 quarantine review 33 of the 42 "no citable lines"
quarantines were the stub shapes (26 `<lb>`-only scaffolds, pointer notes,
figures, headings); the 9 left are glyph-only editions and one lemma-only
apparatus.

## An edition without its wrapper (added 2026-12-26, `DDbDP/17/17847.xml`)

Copied whole, byte-identical, from the canonical working tree
(`canonical/papyri-ddbdp/`, upstream commit
`7a77fa25edee79678f80908b4f7497f1c0b414a9`). Upstream's December 2026
re-edition of SB 6 9085 [16055] (re-edited in APF 50, 2004, p. 179 no. 3)
re-keyed the file (`ddb-hybrid` `apf;50;179_3`, `xml:id`
`sb.6.9085inv16055` unchanged) and, in the same commit, lost the
`<div type="edition" xml:lang="grc">` wrapper: the `r` and `v` textparts sit
directly under `<body>`, 39 numbered lines of Greek. With no edition div
there is no edition language, so the discover peek cannot make a ref of
it. It is the exemplar of that grain: SKIPPED BY RULE at discover and
named in `discovery_skips` (path and hybrid), never dropped silently. It
sits under `DDbDP/` so the discover walk over this directory meets it; the
walk's refs are unchanged.
