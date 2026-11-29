# Project Wulfila fixtures — the Gothic Bible, data release 2026-09-03

Retrieved 2026-11-29 from https://www.wulfila.be/gothic/text/data.zip
("Data files and schemas are also available in one ZIP archive (version
2026-09-03)", https://www.wulfila.be/gothic/download/): 1,521,726 bytes,
sha256 `1f6498c8f4e31d984543d4e48e9a448f77f531c823cf98aa6618708428074f73`.
Licence (https://www.wulfila.be/project/copyright): the Gothic text is
public domain; the linguistic annotations are "freely available for
non-commercial use, provided that appropriate credit is given to the
Wulfila project" — nc.

## Upstream's delivery grains

The download page serves each file on its own URL and all of them in the
zip, which has no top directory:

| grain | what it is | the adapter |
|---|---|---|
| `edition.xml` | TEI P5 edition: 21 books → chapter (leaf/deed/month) → verse (sentence/signature/day) → one `<app>` of one or two `<rdg>` readings | **taken — one document per book, one passage per reading** |
| `tokens.xml` | one `<token>` per TEI `<w>` (same T-id): form, lemma refs, tag refs, var class, emendation | joined onto the edition's tokens |
| `lemmas.xml` | the lemma records (headword, part-of-speech class, inflection class, Streitberg dictionary position) | joined (lemma headword, pos) |
| `grammar.xml` | part-of-speech classes, inflection classes, morphological tags | joined (pos name, tag names) |
| `schema/*.rng` (6) | RELAX NG schemas | **rejected** — validation grammar; skipped by rule |

Served beside the zip and never fetched: the derived plain text
`gothic/text/derived/gotica.txt` (one line per reading — the oracle the
adapter's rendering was verified against, all 4,340 lines), `data.json`,
the pre-TEI `gotica.html`, the retired MS Access database, and Streitberg's
partial 1910 dictionary (`lib/streitberg/1910/text/dictionary.xml`).

Reconciliation against upstream (dry parse of the whole zip): 21 books →
21 documents, 4,340 readings → 4,340 passages (= tokens.xml's 4,340
segments = gotica.txt's 4,340 lines), 67,406 tokens (= the TEI extent),
every one joined; 6 skipped by rule, 0 unrecognized.

## The trimmed files

`release/` is the workdir the tests run against — the zip's root, as the
fetch unpacks it (this README and manifest.yml sit outside it, so the
adapter's unrecognized-file census sees only upstream's files). Every kept
element is upstream's, unchanged; only whole readings (and the
containers left empty by their removal) were cut.

| reading | passage | why |
|---|---|---|
| S1 | `mt:5.15` | the edition's first reading: `<lacunaEnd/>` and a Codex Argenteus `<pb>`; allaim's three-way ambiguous tag |
| S202 | `mt:11.25` | `<unclear>` inside a word, `<lacunaStart/>`; the enclitic inuh = in + uh (subtoken parts); a derivation attribute |
| S220, S221 | `mt:26.70`, `mt:26.70.c` | a two-witness verse (Codex Argenteus, Ambrosianus C) with a `<seg type="diff">` |
| S2058 | `mk:13.16` | seina — three candidate lemmas (an unresolved homograph) |
| S2185 | `mk:explicit` | the `<closer>` (Speyer fragment) |
| S3081, S3082 | `eph:incipit`, `eph:incipit.b` | the `<opener>` in two witnesses |
| S3239, S3240 | `eph:4.23`, `eph:4.23.b` | two witnesses (Ambrosiani A and B); anuþ~þan~niujaiþ, a token with subtokens and no analysis |
| S4193 | `neh:7.13` | `<num value>` and Gothic letter numerals; `<pc>—</pc>` |
| S4226 | `sk:1.1` | the Skeireins: `<quote>` |
| S4301 | `sign:2.1` | the Arezzo deed signature: `<q>` |
| S4302 | `cal:10.23` | the Calendar: `<del>` inside a word |

`edition.xml` keeps the teiHeader's fileDesc and profileDesc (the
creation note the adapter dates by) and drops encodingDesc, revisionDesc
and the front matter (lookup tables the adapter does not read).
`lemmas.xml` keeps the 79 cited lemma records without their `<note>`/
`<meta>` children; `grammar.xml` the cited classes and tags.

## The rejected-grain specimen

- `release/schema/notes.rng` — upstream's smallest schema, whole (line endings
  normalized to LF, trailing whitespace stripped). Counted in
  `discovery_skips` (skipped by rule, with a note), never parsed.

## Re-cutting

Download the zip, check its sha256, unzip, and keep the readings listed
above by their S-ids: in edition.xml remove every other `<rdg>` and the
`<ab>`/division/book left without one; in tokens.xml every other
`<segment>`; in lemmas.xml every record no kept token cites; in grammar.xml
every class/tag no kept record cites.
