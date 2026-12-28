# Perseus fixtures

Real upstream samples from the PerseusDL canonical repos (CLAUDE.md fixture
rules). All files are byte-identical upstream copies except the two Iliad
files — the grc2 edition (P6-1) and the eng4 Butler translation (P8-1b) — and
the two P4 exemplars, Livy and Tacitus (P9-2), each a documented trim of a
large file — see their table rows and manifest.yml.

- **Retrieved:** 2026-07-03, from `master` of
  [PerseusDL/canonical-greekLit](https://github.com/PerseusDL/canonical-greekLit) and
  [PerseusDL/canonical-latinLit](https://github.com/PerseusDL/canonical-latinLit)
  via raw.githubusercontent.com, exact paths below mirrored under
  `greekLit/data/` and `latinLit/data/`.
- **License:** CC BY-SA 4.0 (both repos, `license.md` at repo root; verified
  at retrieval). Attribution: Perseus Digital Library / Trustees of Tufts
  University.
- **Acquisition plan** approved by owner 2026-07-03 (dev-loop §8; packet P2-1).

## Editions (13) — chosen to cover the parser's hard cases

| File | Work | Lang | Why this one |
|---|---|---|---|
| `greekLit/data/tlg0012/tlg001/tlg0012.tlg001.perseus-grc2.xml` | Homer, Iliad (**trimmed**, P6-1) | grc | Structural-retry exemplar: refsDecl units `book`/`line` vs body `div[@subtype="Book"]` — a case mismatch the CapiTainS subtype convention cannot see; recovered from the replacementPattern xpath. Trimmed 2026-07-04 from the local canonical snapshot (synced 2026-07-03): teiHeader whole, book 1 lines 1–10 + 607–611, book 2 lines 1–19 (book boundary and a `<q>`-wrapped line run kept), books 3–24 removed |
| `greekLit/data/tlg0012/tlg001/tlg0012.tlg001.perseus-eng4.xml` | Homer, Iliad, Butler translation (**trimmed**, P8-1b) | eng | Span-grouped parallel-display fixture (P8-1b): CARD-cited prose (`div[@subtype="card"]` under `div[@subtype="book"]`, citation `book.card`) against the line-cited grc sibling — one prose block anchored at each card's first line owns the whole run of Greek lines up to the next card (the "frankly, not that parallel" case the coarse renderer exists for). Trimmed 2026-07-07 from the local canonical snapshot (synced 2026-07-03): teiHeader + translation div kept, book 1 reduced to its first two cards (1.1, 1.40), later cards and books 2–24 removed |
| `greekLit/data/tlg0013/tlg013/tlg0013.tlg013.perseus-grc2.xml` | Homeric Hymn 13 (Demeter) | grc | Minimal case: flat single-level `line` citation (`<l n>` under `div[@type=edition]`), 3 lines total |
| `greekLit/data/tlg0013/tlg014/tlg0013.tlg014.perseus-grc2.xml` | Homeric Hymn 14 (Mother of the Gods) | grc | Second document of the same scheme → multi-document corpus for conformance |
| `greekLit/data/tlg0031/tlg024/tlg0031.tlg024.perseus-grc2.xml` | New Testament, 2 John | grc | Two-level `chapter`/`verse` citation via nested `div[@subtype]`; multiple `<ti:title>` aliases in work metadata |
| `latinLit/data/stoa0045/stoa013/stoa0045.stoa013.perseus-lat2.xml` | Ausonius, Genethliacon | lat | `line` citation nested under a structural, NON-citeable `div[@subtype=section]`; older EpiDoc schema declaration (8.19 + schematron PI) |
| `greekLit/data/tlg0013/tlg013/tlg0013.tlg013.perseus-eng2.xml` | Homeric Hymn 13, Evelyn-White translation | eng | Parallel-translations fixture (P7-4): `div[@type="translation"]`, ONE merged `<l n="1">` covering the grc edition's three lines — the honest one-sided alignment case. Copied whole from the local canonical snapshot 2026-07-07 |
| `greekLit/data/tlg0031/tlg024/tlg0031.tlg024.perseus-eng2.xml` | 2 John, World English Bible translation | eng | Parallel-translations fixture (P7-4): `div[@type="translation"]` with the same two-level `chapter`/`verse` citation as the grc edition, 13 verses each — full citation-suffix pairing. Copied whole from the local canonical snapshot 2026-07-07 |
| `latinLit/data/phi0914/phi0011/phi0914.phi0011.perseus-lat3.xml` | Livy, Ab Urbe Condita I (**trimmed**, P9-2) | lat | P4-fallback exemplar, the DOMINANT legacy sub-shape (~64 of 167 census files): P5 namespace but a `refState`-only refsDecl (no cRefPattern), one `div[@type="book" n="1"]` with `milestone unit="chapter"/"section"` streams — first ladder rung, milestone-hierarchy citation `1.pr.1`–`1.2.6` incl. the non-numeric praefatio chapter `n="pr"`. Trimmed 2026-07-08 from the local canonical snapshot (synced 2026-07-07): teiHeader + book div, chapters pr/1/2 kept whole, chapters 3–60 removed |
| `latinLit/data/phi1351/phi004/phi1351.phi004.perseus-eng1.xml` | Tacitus, Histories, Church/Brodribb translation (**trimmed**, P9-2) | eng | P4-fallback exemplar, true TEI P4: `<TEI.2>` DOCTYPE, unnamespaced, numbered `div1[@type=book]`/`div2[@type=chapter]` containers (citation `1.1`–`2.2`), undefined ISO entities (`&aelig;`) resolved from the parser's fixed table, `<head>` apparatus dropped. Trimmed 2026-07-08 from the local canonical snapshot (synced 2026-07-07): books 1–2 each reduced to chapters 1–2, rest removed |
| `latinLit/data/phi0692/phi012/phi0692.phi012.perseus-lat1.xml` | Appendix Vergiliana, De Institutione Viri Boni | lat | P4 ladder rung 2 (lb-per-line): TEI.2 verse with NO divs and NO milestones — the poem's 26 lines exist only as `<lb n>` marks. Copied whole from the local canonical snapshot 2026-07-08 |
| `latinLit/data/stoa0045/stoa001/stoa0045.stoa001.perseus-lat2.xml` | Ausonius, De Bissula | lat | Name-union replacementPattern step (the 2026-11-13 quarantine review): `…/tei:div[@n='$1']/*[self::tei:p or self::tei:l][@n='$2']` cites a prose preface `<p n>` and verse `<l n>` alike under the poem div — the subtype pass trips on its depth, the structural retry reads the union as an xpath engine would (`pr.1`, `1.1`…, 41 passages). Copied whole, with its work `__cts__.xml`, from the local canonical snapshot 2026-11-13 |
| `latinLit/data/stoa0058/stoa028/stoa0058.stoa028.perseus-eng1.xml` | Boethius, Quomodo Trinitas, Stewart/Rand translation | eng | P4 ladder rung 3 (p ordinals): TEI.2 with a bare `<p>` body — no citation apparatus at all; passages are 1-based `<p>` ordinals (the empty first p mints nothing, citations run 2–7). Copied whole from the local canonical snapshot 2026-07-08 |

Each edition is accompanied by its work-level `__cts__.xml` and the
textgroup-level `__cts__.xml` (9 metadata files total) — the adapter resolves
titles, URNs, and edition-vs-translation from these. The tlg0012 metadata
files were copied whole from the local canonical snapshot (P6-1). The four P4
fixtures (P9-2) carry NO `__cts__.xml` deliberately: phi0914's work level has
none upstream and the adapter must tolerate the gap (edition-vs-translation
classification is slug-driven), so their refs discover with a nil title.

## Upstream structure notes (verified at retrieval)

- Path pattern `data/<textgroup>/<work>/<tg>.<work>.<edition>.xml`; the CTS
  namespace (greekLit/latinLit) is the repo, not a path segment.
- `div[@type="edition"]/@n` carries the full CTS edition URN.
- Trust the `refsDecl` `cRefPattern`s for citation levels, not div nesting —
  structural divs exist that are not citation levels (see Ausonius).
- Edition slugs encode language + version (`perseus-grc2`, `perseus-lat2`);
  translations (`perseus-eng*`) sit as sibling files in the same work dir,
  distinguished in `__cts__.xml` as `<ti:translation>` vs `<ti:edition>`.
- Translation bodies use `div[@type="translation"]` where original-language
  editions use `div[@type="edition"]` (785 of 786 `perseus-eng*` files in the
  canonical snapshot; the lone exception, tlg0057.tlg010.perseus-eng2, uses
  `edition`). Version tokens on `perseus-eng<n>` are pure digits upstream
  (eng1–eng6; no letter suffixes as of the 2026-07-03 snapshot).
- English translations may merge the original's citation units: Hymn 13's
  translation is a single `<l n="1">` covering the Greek's three lines; the
  Iliad Butler translation (eng4, now fixtured) cites by `book`/`card` where
  the Greek cites by `book`/`line`, so only card-initial suffixes coincide and
  each card owns the run of Greek lines up to the next (P8-1b span grouping).
- Mixed content inside citation units: editorial `<milestone unit="card|Para">`
  markers appear inside `<l>` elements.
- Some upstream works lack `__cts__.xml` entirely (e.g. phi0692) — these
  candidates were verified complete; the adapter must tolerate the gap.
- A legacy pre-P5 vintage exists (167 perseus-latin files at the P9-2 census):
  no `div[@type="edition"|"translation"]`, no CTS `cRefPattern` — citation
  lives in numbered container divs (`<div1 type="book">`, `<div type="book">`),
  `<milestone unit="chapter|section" n>` streams, numbered `<lb/>` verse
  marks, or nothing but `<p>` order. True-P4 files (`<TEI.2>` DOCTYPE)
  reference an unfetchable DTD and use undefined ISO entities (`&aelig;`,
  `&mdash;`); libxml2's Reader streams past them as entity-reference nodes.
  The legacy refsDecls (`<refState>`/`<state>`) frequently CONTRADICT the
  body (phi0692 declares book.chapter.section over lb-only verse), which is
  why the P4 fallback mints citation from the body, never the declaration.

## Inline-layer samples (`inline/`)

Two trimmed real files, under `inline/` so the main greekLit discover is
untouched (the `strays/` precedent), exercising the EpidocParser's inline
layers (persName/placeName/name with `@key`, `<note>`, `<foreign>`,
`<q>`/`<quote>` → passage annotations). Cut 2026-10-18 from the local
canonical snapshot (`canonical/perseus-greek/`), header kept whole, no
`__cts__.xml` (the parser test passes the urn):

- `inline/data/tlg7000/tlg001/tlg7000.tlg001.perseus-grc10.xml` — the Greek
  Anthology (Paton, vol. 5): epigrams 13.1, 13.2 and 14.3 kept. Each epigram
  opens with a `<docAuthor><persName xml:lang="lat" key="tlg-NNNN">`
  attribution wrapping a `<foreign xml:lang="lat">` author name — the TLG
  author id as `@key`; 14.3 carries a `<q>`.
- `inline/data/tlg0014/tlg001/tlg0014.tlg001.perseus-eng2.xml` — Demosthenes,
  Olynthiac 1 (Vince, Loeb): sections 8, 9, 14 and 20 kept. placeNames keyed
  both `tgn,<id>` (Getty TGN) and `perseus,<Name>` (the Perseus gazetteer),
  `<note resp="Loeb">` with nested placeName/date/foreign, `<q
  type="spoken">`.

## Citation-depth samples (`structural/`)

Two latinLit editions whose CTS cRefPattern declares more regex groups
than its replacementPattern xpath binds — the subtype pass refuses them
on depth, and the structural retry cites by the components the xpath
binds. Trimmed 2026-12-26 from the local canonical snapshot
(`canonical/perseus-latin/`), header kept whole, no `__cts__.xml` (the
parser test passes the urn); under `structural/` so the main latinLit
discover is untouched:

- `structural/data/phi0474/phi057/phi0474.phi057.perseus-eng2.xml` —
  Cicero, Letters to Atticus, Shuckburgh's English as revised upstream
  2026-12. Letters are cited by one id ("1_5", "4_4a", "4_17_16"), but
  the matchPattern
  `([0-9]+_[0-9]+[a-z]?(_[0-9]+(_[0-9]+)?)?)` nests two optional groups,
  so a group count reads three levels. Letters 1_5 and 1_6 kept. The
  same shape (two or three groups, one bind) is shared by Letters to his
  Friends, to Quintus and to Brutus (phi056, phi058, phi059 eng2).
- `structural/data/phi0474/phi042/phi0474.phi042.perseus-lat2.xml` —
  Cicero, Topica: matchPattern `(\w+).(\w+)` over
  `…/tei:div/tei:div[@n='$1']`; the header's citeStructure agrees with
  the xpath (one level, section). The sigla div (`n="sigla"`) and
  sections 1-2 kept.
## Two-reading samples (`choice/`)

Two trimmed real latinLit editions whose `<choice>` elements hold two
readings of one place, under `choice/` so the main latinLit discover is
untouched. Cut 2026-12-26 from the local canonical snapshot
(`canonical/perseus-latin/`), header kept whole, no `__cts__.xml` (the
parser test passes the urn):

- `choice/data/phi0914/phi001/phi0914.phi001.perseus-lat2.xml` — Livy,
  Ab urbe condita (Weissenborn–Müller). The transcription keeps the
  print's misreadings as `<sic>` beside the editor's `<corr>` (3,853
  choices in the whole file). Sections kept: 1.1.1 (no choice), 1.8.2
  and 1.8.3 (`<sic>` before `<corr>`), 4.17.1 (a choice inside `<del>`),
  21.1.1 (two choices: "Uarthagmienses"/"Carthaginienses",
  "nomano"/"Romano") and 22.2.1 (the file's one `<corr>` written before
  its `<sic>`); every other division removed, blank lines squeezed.
- `choice/data/phi0690/phi003/phi0690.phi003.perseus-lat2.xml` — Vergil,
  Aeneid: 2.195–198 (`<orig>Larissaeus</orig><reg>Larisaeus</reg>`) and
  12.210–212 (`<sic>gesture</sic> <corr>gestare</corr>`) kept; the other
  lines and books removed.
- `choice/data/phi0119/phi006/phi0119.phi006.perseus-lat2.xml` — Plautus,
  Casina (Leo), cut 2026-12-27: act 2 scene 3 lines 243c–246 and scene 6
  lines 415c–416b kept (245 and 416 wrap the printed abbreviation inside
  its expansion, `<choice><expan><abbr>lustratu's</abbr><ex>lustratus
  es</ex></expan></choice>`); every other division removed.
- `choice/data/phi0119/phi016/phi0119.phi016.perseus-lat2.xml` — Plautus,
  Pseudolus (Leo), cut 2026-12-27: act 1 scene 2 lines 206_207b–209 kept
  (208: the same wrapping with no `<choice>`,
  `mórigeru<expan><abbr>’</abbr><ex>s e</ex></expan>s`); every other
  division removed.

## Edition-coverage samples (`versions/`)

Trimmed real files for the rule that decides which editions of one work
and language load (`Perseus#kept_editions`), under `versions/` so the main
discovers are untouched. Cut 2026-12-26 from the local canonical snapshots
(`canonical/perseus-latin/`, `canonical/perseus-greek/`): teiHeader kept
whole, `__cts__.xml` kept whole, the body reduced to the named top-level
units, each to its first two chapters and their first two sections (a DOM
cut: removed divs only, nothing rewritten).

- `versions/latinLit/data/phi0914/phi001/` — Livy, Ab urbe condita, the
  work upstream merged from its per-book folders. `perseus-lat5`
  (Weissenborn–Müller, Berlin; upstream books 31–45) kept books 31 and 43;
  `perseus-lat4` (Loeb; upstream books 1–5, 8–10, 21–30, 43–45) books 1
  and 43; `perseus-lat2` (Weissenborn–Müller, Teubner; upstream books
  1–45, periochae and fragments, of which the parser reads books 1–10 and
  21–45) books 1, 6 and 31. `perseus-lat3` (OCT, books 1–10 and 21–30)
  is left out: it adds nothing lat2 does not.
- `versions/greekLit/data/tlg0007/tlg067/` — Plutarch, Moralia: `perseus-eng4`
  (Simon Ford) sections 1–2; `perseus-eng3` (Frank Cole Babbitt, Loeb) the
  same labels plus its one "intro" section. Two translators: the labels
  nearly match, the English does not.
- `versions/greekLit/data/tlg0527/tlg018/` — the Septuagint's 2 Esdras, cut
  2026-12-27: upstream files Ezra (eng3) and Nehemiah (eng4), both the World
  English Bible, as two editions of one work, both cited chapter.verse;
  chapter 1 of each kept (every Ezra label is a Nehemiah label, none of its
  text is).
- `versions/greekLit/data/tlg0557/tlg003a/` — Epictetus, Enchiridion:
  `perseus-eng4` (Thomas Wentworth Higginson) cites section.sentence
  (section A, sentences 1–3); `perseus-eng3` (George Long) cites sentence
  alone (preface, 1, 2).
- `versions/greekLit/data/tlg0012/tlg001/` — Homer, Iliad, the
  two-translator pair: `perseus-eng4` (Samuel Butler, 1898) and
  `perseus-eng3` (A. T. Murray, Loeb 1924–1925), each cut to book 1's
  first two cards (Butler 1.1 and 1.40, Murray 1.1 and 1.33); the textgroup
  and work `__cts__.xml` kept whole. Cut 2026-12-26 by the same DOM cut
  (removed divs only; Nokogiri re-serialises attribute whitespace).

## Superseded attic copy (`attic/`)

A work folder with its attic, for the rule that skips an attic copy which
does not parse while its work holds a live edition of the same language
(`Perseus#parse`, "Superseded attic copies"). Cut 2026-12-26 from the
box's `canonical/perseus-latin/` (a DOM cut: trailing body children
removed, nothing rewritten).

The test assembles a workdir from the two halves: `live/` is the work's
live tree, `retired/` goes under the workdir's `.attic/` (a dot folder is
not kept in the fixture tree itself).

- `attic/latinLit/retired/data/phi0474/phi051/phi0474.phi051.perseus-eng1.xml`
  — Cicero, Cato Maior, Falconer's translation as upstream encoded it
  until it was replaced: the header declares div citation (chapter/section divs)
  over a body cited by milestones, so it does not parse. Upstream deleted
  it; the box keeps it in the attic. Kept: the teiHeader and the first
  six children of the translation div (sections 1–3).
- `attic/latinLit/live/data/phi0474/phi051/phi0474.phi051.perseus-eng2.xml` —
  its live successor, the same translation re-encoded with section divs.
  Kept: the teiHeader and the first three section divs.
