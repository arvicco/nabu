# cag-tei fixtures

Retrieved 2026-12-25 from https://github.com/iwatanaoyay7/cag-tei, branch
`main` at commit `523998adec6cfc398acce773c9eb1f176fbddbd5` (2026-12-22,
release v1.3.0; Zenodo doi:10.5281/zenodo.25514392): CAG-TEI, the
Commentaria in Aristotelem Graeca (Berlin: Reimer 1882–1909) in TEI P5, by
Tomomi Nakayama and Naoya Iwata (Nagoya University, Humanitext). Licence,
the repository's LICENSE, verbatim: "The printed edition reproduced here
(Commentaria in Aristotelem Graeca, Berlin: Reimer, 1882–1909) is in the
public domain. The transcription, encoding and metadata in this repository
are licensed under the Creative Commons Attribution 4.0 International License
(CC BY 4.0)." Text machine-read from the page images by models (Gemini) and
checked on the page images by the editors (the README's "How the text was
made"; each file's editorialDecl).

`LICENSE` is upstream's own, whole (upstream's README is quoted in the
adapter's class comment, not copied: this file takes its name).

## Files

- `tei/tlg4026/tlg003/tlg4026.tlg003.humanitext-grc1.xml` — Anonymus,
  Fragmentum paraphrasis in Aristotelis rhetorica (CAG XXI.2, pp. 330–334),
  WHOLE (re-serialized through Nokogiri). Pins: an uncounted title line
  (`lb` without `@n`, key 330.0a, a Latin title in a Greek file), apparatus
  entries citing one and two lines (331.12: `n="12"` and `n="12-13"`), the
  Bekker numbers printed in brackets inside the text (`milestone
  unit="bekker" rend`), Spengel's older-edition line numbers, an unattached
  apparatus footnote at a page end (331).
- `tei/tlg2001/tlg044/tlg2001.tlg044.humanitext-lat1.xml` — Themistius, the
  Metaphysics Λ paraphrase in Moses Finzi's Latin (CAG V.5), TRIMMED to its
  head and section 1 (pp. 1–4; sections 2 onward removed). Pins: a Latin
  document, an uncounted line inside the head ("Versio Finzii", 1.3a).
- `tei/tlg4034/tlg005/tlg4034.tlg005.humanitext-grc1.xml` — Michael of
  Ephesus, In librum de animalium incessu (CAG XXII.2), TRIMMED to lemmata
  0–5 (pp. 135–146; lemmata 6 onward removed, so the orphan page break 147
  stays with no lines). Pins: lemma divisions with the Bekker reference
  printed before the lemma (`milestone unit="bekker"` standing before the
  quote's first `lb`), `quote type="lemma"`, a misprint kept as
  `choice/sic/corr` (145.6), a First1KGreek collation witness in the header.
- `metadata/works.tsv` — upstream's catalogue, TRIMMED to the header row and
  the three rows of the files above.
- `provenance/cag-21-2-bracketed-folios-2026-12-03.tsv` — TRIMMED to the
  header and three rows: the specimen of the rejected provenance grain.

## Delivery grains

| grain | taken? |
|---|---|
| `tei/<textgroup>/<work>/<urn>.xml` — one commentary (59 in v1.3.0) | **the document**, its CTS urn; passage = printed line, cited `<page>.<line>` |
| `metadata/works.tsv` — one row per file | read as the document's catalogue metadata (volume, editor, year, scans, First1K twin) |
| `provenance/*.tsv` — two lists of upstream's encoding decisions for CAG XXI.2 (Bekker marks, bracketed folios) | **skipped by rule** (`discovery_skips`), specimen pinned |
| `docs/encoding.md`, `CHANGELOG.md`, `CITATION.cff`, `.zenodo.json`, `.github/` | not text; not walked |

Upstream's own count (README table, v1.3.0): 59 files, 474,795 lines,
217,044 apparatus entries, 71,482 older-edition references. A dry parse of
the whole clone (2026-12-25) gives 59 documents and 474,127 passages — the
other 668 lines carry no text (their annotations move on) — with every
apparatus entry and older-edition reference annotated.
