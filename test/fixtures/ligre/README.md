# LiGre Lemma Bank — fixture

Source: LiGre, the Lemma Bank for Ancient Greek (Ghent University;
Swaelens, Mambrini and Passarotti 2026), built on the LiLa model.
Repository: https://github.com/ligre-lod/ligre_lemmabank, tag `v0.8.1`
(issued 2026-11-18). Zenodo (citable, all versions):
https://doi.org/10.5281/zenodo.24085996

License: **CC BY-SA 4.0** for the data (`LICENSE-DATA.md`, kept whole
here: "The LiGre Lemma Bank data is licensed under the Creative Commons
Attribution-ShareAlike 4.0 International licence (CC BY-SA 4.0)"; the
code is MIT, `LICENSE`) → house class `attribution`.

Retrieved: 2026-12-13.

## Delivery grains (upstream serves)

| Grain | Upstream count (v0.8.1) | Module |
|---|---|---|
| `ttl/ligre_lemmabank.ttl` — the lemma bank in Turtle, one block per lemma | 100,200 `lila:Lemma` blocks + 3 retired IRIs (VoID: 100,200 / 100,203 entities) | **read** by `Nabu::Ligre` (the sparse cone) |
| `data/ligre_lemmas.tsv`, `data/ligre_wr_lv.csv`, `data/lemma_ids.tsv` — the source tables the dump is built from | 100,323 rows (its WR spelling clusters collapse into extra writtenReps) | outside the cone (the dump carries the same data) |
| `data/corrections/`, `loader/`, `database/`, `ontop/`, `queries/`, `scripts/`, `shapes/` | — | outside the cone (pipeline, not data) |
| `ttl/*_void.ttl`, `ttl/*_description.ttl`, `ttl/corpora/`, `ttl/linksets/` — dataset descriptions, the PapyGreek–LiGre corpus description, the IGVLL linkset | — | outside the cone |

## What this is

`ttl/ligre_lemmabank.ttl` is a **verbatim trimmed slice** of the upstream
26.7 MB dump: the `@prefix` header whole, then these real blocks
byte-verbatim in upstream file order:

- `1` α — noun, neuter; and `100049` α — numeral: a homograph pair.
- `100047` Λυσίμαχος — proper_noun, masculine.
- `10220` ἀπενέπω — verb, two writtenReps (ἀπενέπω / ἀπεννέπω) on a
  continuation line.
- `23459` δίχα — a retired IRI: rdfs:label, dcterms:isReplacedBy `23458`,
  owl:deprecated true; and `23458` δίχα — the adverb that replaces it.
- `54223` λόγος — noun, masculine.
- `100152` δέομαι and `20474` δέω — each a lila:lemmaVariant of the other.
- `15308` αὐτοκράτωρ — the README's example lemma.
- `LemmaBank` — the dataset description block (not a lemma; skipped).

No triples were invented or edited. The real distribution lands under
`canonical/ligre/ttl/ligre_lemmabank.ttl` via `nabu sync ligre`.
