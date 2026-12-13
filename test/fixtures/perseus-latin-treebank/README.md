# Perseus Latin Dependency Treebank 2.1 fixtures

Real upstream samples from the Ancient Greek and Latin Dependency
Treebank release (CLAUDE.md fixture rules: trimmed real files only).

- **Retrieved:** 2026-12-13, from
  <https://github.com/PerseusDL/treebank_data> (branch `master`, last
  pushed 2024-06-19), the files under `v2.1/Latin/texts/` and
  `v2.1/Greek/texts/`.
- **License:** the repository README: "Contents of this repository are
  licensed under a Creative Commons Attribution-ShareAlike 3.0 United
  States License" (creativecommons.org/licenses/by-sa/3.0/us/);
  "Copyright 2014 The Perseus Digital Library, Tufts University". No
  separate LICENSE file is served. Credit the Perseus Digital Library
  and the treebank's annotators (each file's `respStmt`).
- **Layout:** mirrors upstream: `v2.1/Latin/README.md` (whole — the
  release notes and the table of texts the adapter's work table
  transcribes), `v2.1/Latin/texts/<cts>.xml`, `v2.1/Greek/texts/<cts>.xml`.
- **Trim rule:** the `<treebank>` root and the whole `<header>` kept
  byte-verbatim; inside `<body>` only the listed `<sentence>` elements,
  byte-verbatim, in file order; `</body></treebank>` restored.

## Delivery grains (upstream serves)

| Grain | Upstream count (v2.1) | Adapter |
|---|---|---|
| `v2.1/Latin/texts/*.xml` — one treebanked work per file | 12 files, 4,936 sentences / 79,670 words | **the document** (sentence = passage) |
| `v2.1/Greek/texts/*.xml` — the Greek half (AGDT) | 34 files, 33,555 sentences | skipped by rule, counted ("held through ud's UD_Ancient_Greek-Perseus and GLAUx's hand-annotated copy"); outside the sparse cone |
| `v2.1/Latin/README.md`, `TAGSET.txt`, `TAGSET.xml`, the Harrington tagset PDFs | 5 files | in the cone, read by no code (the README is the source of the work table) |
| `v1`, `v1.6`, `v2.0`, `AGDT2`, `IGDS`, `transformations` (older releases, the Greek IGDS set, XSLT) | — | outside the cone, never fetched |

## Files

| Fixture | Sentences kept | Role |
|---|---|---|
| `v2.1/Latin/texts/phi0448.phi001.perseus-lat1.tb.xml` | 1–4 (Gal. 2.1) | Caesar: `subdoc` citation, per-word `cite`, homograph lemmas, hyphenated `-que`, an artificial node (sentence 4) |
| `v2.1/Latin/texts/phi1351.phi005.perseus-lat1.tb.xml` | 1–3 | Tacitus, Historiae 1.1–2 (the biblStruct says "Annales"): empty `subdoc`, lemmas without homograph indices |
| `v2.1/Latin/texts/tlg0031.tlg027.perseus-lat1.tb.xml` | 1–4, 13, 29 | the Vulgate Apocalypse (an unrevised file, `urn:cts:greekLit`): an all-but-artificial sentence (4), a quotation mark with an empty postag (13), empty lemmas (29) |
| `v2.1/Greek/texts/tlg0540.tlg015.perseus-grc1.tb.xml` | 1–2 | REJECTED specimen — Lysias 15, a Greek file: skipped by rule |
| `v2.1/Latin/README.md` | whole | the release notes |
