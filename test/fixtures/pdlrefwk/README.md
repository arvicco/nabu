# pdlrefwk fixture

Trimmed REAL excerpts of PerseusDL/canonical-pdlrefwk, retrieved
2026-12-13 from https://github.com/PerseusDL/canonical-pdlrefwk (branch
master, head 02768b0c37d6102be4899fc0eb57f9d348195243). License: README
"these texts may be freely distributed under a CC BY-SA 4.0 license …
You credit Perseus"; repository licence CC-BY-SA-4.0.

## Delivery grains

The repository serves six TEI files under `data/`, one per work (plus
`__cts__.xml` catalog stubs and readme files, metadata only):

- `viaf66541464/001/viaf66541464.001.perseus-eng1.xml` (20,190,148 B) —
  Liddell and Scott, *An Intermediate Greek-English Lexicon* (1889):
  PersDict P4, `<entry>` per headword — **ACCEPTED** (shelf
  middle-liddell). The README's `perseus-eng2` twin is gone upstream.
- `viaf88890045/001/viaf88890045.001.xml` (24,375,971 B) — Smith's
  *Dictionary of Greek and Roman Antiquities* (1890): `<div
  type="entry">` per article — **ACCEPTED** (smith-antiquities). Not
  well-formed as served: a run of `<!ENTITY>` declarations precedes the
  root with no DOCTYPE, and HTML entity names are used undeclared.
- `viaf88890045/002/viaf88890045.002.xml` (30,544,537 B) — Smith's
  *Dictionary of Greek and Roman Geography* (1854) — **ACCEPTED**
  (smith-geography); HTML entity names undeclared.
- `viaf88890045/003/viaf88890045.003.perseus-eng1.xml` (36,481,106 B)
  — Smith's *Dictionary of Greek and Roman Biography and Mythology*
  (1848): `<div type="textpart" subtype="entry">` per person —
  **ACCEPTED** (smith-biography).
- `viaf32364342/001/viaf32364342.001.xml` — Zoëga's Old Icelandic
  dictionary — **REJECTED** (already held as the zoega shelf).
  Specimen pinned.
- `viaf39744457/001/viaf39744457.001.perseus-eng1.xml` — Allen and
  Greenough's *New Latin Grammar* — **REJECTED** (a grammar, not a
  headword-keyed work). Specimen pinned.

Reconciliation (dry parse of the four full files, 2026-12-13): 36,491 +
3,404 + 19,893 + 10,292 = 70,080 entries, 2 files skipped by rule. The
Antiquities' 3,409 entry divs include 5 numbered-sense divs folded into
their 3 articles; upstream advertises no per-work totals.

## Cut (byte-verbatim line ranges, closing tags re-added)

- Middle Liddell: the header, letter Α with ἀάατος, ἀαγής, ἄαπτος,
  ἄατος (n0–n3), the compound-verb entry ἀπαλάομαι (n3639), letter Λ
  with λόγος (n19870 — carries `&mdash;`/`&equals;`).
- Antiquities: line 1 with the stray `<!ENTITY>` run, the header and
  front matter, letter A with ABACTORES (a bare see-pointer), ABACULUS
  (betacode Greek, a byline), AEDILES (the probe article) and ARENA (its
  numbered-sense divs nested as entry divs).
- Geography: the header, letter A with ABACAENUM, ABAE and ABDERA (its
  subentry divisions).
- Biography: the header, letter A with Abaeus, Abantidas (a dated
  person), Abdias (work lists) and Antipater 13 (the outer article
  holding Antipater 13a and 14).
- Zoëga: its first 45 lines. Allen and Greenough: its first 230 lines.

## Refresh

Re-fetch from master and re-cut the same entries by id.
